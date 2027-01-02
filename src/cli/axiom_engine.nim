import core/trusted/layer_declaration
axiomLayer "presentation"
{.push raises: [].}
import core/trusted/verification_result_types as vrt
import gate/semantic_alias_mapper
import verification/accounting/run_accounting except VerificationOutcome
import engine/proof_certificate
import cli/[cli_surface_generated, cli_outcome, cli_types, config_loader, external_subject_registry, lean_verify_cmd, payload_bridge, proof_gate, proposition_intake, queue_limit, kani_lane_cli, rust_lane_cli, verdict_display, version_cli, shared/baseline_snapshot_core, selection_state, frontier_selection, topology_cli, wf_render, wf_runners, wf_runners_common, wf_state]
import core/[axiom_pragmas, types/asi_types, types/universe_types, domain_types, orchestration/pipeline_dispatch, orchestrator/orchestrator_types, proof/proof_budget, proof/proof_integrity, results, parsers/safe_parsers, sorter/sorter_core, telemetry/metrics, topology/symbol_interning, topology/verified_set, topology/topology_engine, trusted/axiom_ir, trusted/axiom_ir_helpers, trusted/semantic_fact_types, trusted/specification_artifact, trusted/claim_authority, trusted/assurance_profile, trusted/claim_projection, deterministic_cas_key, trusted/fingerprint_generator, trusted/env_access, trusted/env_types, types/refactor_task_types, types/verification_tier, types/obligation_evidence, types/execution_plan, json/json_utils, crypto/hash_kernel, types/pipeline_core_types, context/run_context, utils/constants, utils/repo_root, json/std_redirect, parser_utils, trusted/pnode_to_canon, trusted/ast_to_ir]
import std/[algorithm, json, monotimes, options, os, osproc, sets, strutils, tables, terminal, typedthreads, times]
import verification/[batch_uap/ir_pipeline_runner, cert_writer, state_persistence, obligation/candidate_eligibility, obligation/verification_decision_authority, obligation/identity, obligation/lean_kernel_boundary, obligation/kernel_acceptance_authority, obligation/canonical_verification, counterexample_replay, selection/selection_digests, accounting/execution_context, cert_vault_role, certificate_manager, pipeline_state_types, unified_trajectory, universal_pipeline, vault_manifest, global_symbol_graph]
import infrastructure/[external_ir_materializer, evidence_artifact_io, logging_facade]
import core/topology/verified_frontier
import core/types/residual_monad
import core/progress/lexicographic_terminator
import verification/batch_uap/loop_driver
import verification/selection/closure_evaluation
import verification/verified_set_hydration
import verification/proof_universe_commit
import verification/selection/selection_engine
import verification/batch_uap/refactor_executor
import verification/batch_uap/refactor_vfs
import verification/cross_validation
from core/trusted/trust_commit import activeJournalRoot, repoRootForPath

# Re-exports of moved external-subject overlay and jrpc-errclass lane symbols.
export external_subject_registry.SidecarSubjectPin, external_subject_registry.SidecarAdoptionRecord, external_subject_registry.ExternalCandidateCensus, external_subject_registry.Base36OverlayDomain, external_subject_registry.Base32RemOverlayDomain, external_subject_registry.Base36CoutOverlayDomain, external_subject_registry.TomlD2AgentOverlayDomain, external_subject_registry.NimLibp2pBytesviewSliceDomain, external_subject_registry.SidecarProposition, external_subject_registry.SidecarDomain, external_subject_registry.SidecarParseResult, external_subject_registry.isRegistryEligible, external_subject_registry.runtimeSpecOverlayPath, external_subject_registry.Base36SizingOverlayFile, external_subject_registry.Base36SizingCompositeName, external_subject_registry.loadBase36OverlayDomain, external_subject_registry.overlayDeclaresSubject, external_subject_registry.Base32RemOverlayFile, external_subject_registry.Base32RemCandidateName, external_subject_registry.loadBase32RemOverlayDomain, external_subject_registry.overlayDeclaresRemSubject, external_subject_registry.coutRegistryEntryRelPath, external_subject_registry.Base36CoutCandidateName, external_subject_registry.validateCoutOverlayNode, external_subject_registry.loadBase36CoutOverlayDomain, external_subject_registry.overlayDeclaresCoutSubject, external_subject_registry.TomlD2AgentOverlayFile, external_subject_registry.D2AgentDefectCarrierName, external_subject_registry.D2AgentControlCarrierName, external_subject_registry.D2AgentReplayTemplateId, external_subject_registry.d2AgentReplayHarnessBody, external_subject_registry.validateTomlD2AgentOverlayNode, external_subject_registry.loadTomlD2AgentOverlayDomain, external_subject_registry.overlayDeclaresD2AgentSubject, external_subject_registry.d2AgentCarrierTargetRouting, external_subject_registry.nimLibp2pBytesviewSliceOverlayPath, external_subject_registry.BvSliceLenDefectCarrierName, external_subject_registry.BvSliceLenControlCarrierName, external_subject_registry.BvSliceLenDefectLawName, external_subject_registry.BvSliceLenControlLawName, external_subject_registry.BvSliceLenReplayTemplateId, external_subject_registry.validateNimLibp2pBytesviewSliceOverlayNode, external_subject_registry.loadNimLibp2pBytesviewSliceOverlayDomain, external_subject_registry.overlayDeclaresLibp2pBytesviewSubject, external_subject_registry.libp2pBytesviewCarrierTargetRouting, external_subject_registry.verifyLibp2pBytesviewSubjectPin, external_subject_registry.verifyTomlD2AgentSubjectPin, external_subject_registry.NimSidecarOverlayFile, external_subject_registry.SidecarGrammarV1, external_subject_registry.sidecarCarrierName, external_subject_registry.overlayDeclaresSidecarSubject, external_subject_registry.parseSidecarClosedExpr, external_subject_registry.validateSidecarOverlayNode, external_subject_registry.loadNimSidecarOverlayDomain, external_subject_registry.verifySidecarSubjectPin, external_subject_registry.NimLibp2pTicketWaitDomain, external_subject_registry.TicketWaitDefectCarrierName, external_subject_registry.TicketWaitControlCarrierName, external_subject_registry.TicketWaitDefectLawName, external_subject_registry.TicketWaitControlLawName, external_subject_registry.TicketWaitReplayTemplateId, external_subject_registry.nimLibp2pTicketWaitOverlayPath, external_subject_registry.validateNimLibp2pTicketWaitOverlayNode, external_subject_registry.loadNimLibp2pTicketWaitOverlayDomain, external_subject_registry.validateSubjectIntakeAgainstSource, external_subject_registry.SubjectIntake
export proposition_intake.JrpcErrclassRegionKind, proposition_intake.JrpcErrclassRegion, proposition_intake.JrpcErrclassMappingEntry, proposition_intake.JrpcErrclassInstance, proposition_intake.JrpcErrclassDomain, proposition_intake.JrpcErrclassConjunction, proposition_intake.JrpcErrclassParseResult, proposition_intake.errclassCarrierName, proposition_intake.deriveJrpcErrclassConjunction, proposition_intake.promoteJrpcErrclassConjunction, proposition_intake.JrpcErrclassOverlayFile, proposition_intake.JrpcErrclassGrammarV1, proposition_intake.JrpcErrclassBaseClass, proposition_intake.JrpcErrclassCodomain, proposition_intake.JrpcErrclassReplayTemplateId, proposition_intake.overlayDeclaresJrpcErrclassSubject, proposition_intake.parseErrclassClosedExpr, proposition_intake.errclassCanonicalSpecClauses, proposition_intake.validateJrpcErrclassOverlayNode, proposition_intake.loadJrpcErrclassOverlayDomain, proposition_intake.errclassClassifyModel, proposition_intake.errclassTagMatrixBlock, proposition_intake.jrpcErrclassCarrierTargetRouting

template stateJoin(parts: varargs[string]): string =
  ## WP2-a: AXIOM_STATE_DIR-aware path join (subject immutability).
  block:
    var acc = block:
      let v = getEnv("AXIOM_STATE_DIR")
      if v.len > 0: v else: getCurrentDir()
    for p in parts:
      acc = joinPath(acc, p)
    acc

## ProofTask represents a fully-parsed, normalized proof request.
type
  ProofTask* = object
    limit*: QueueLimit
    vaultDir*: string
    emitJson*: bool
    attemptCapture*: AttemptCapture
    maxRounds*: int
    target*: string
    fresh*: bool                    ## --fresh — no prior verification result may satisfy a unit
    planPath*: string               ## --plan <path> — consume an ExecutionPlan JSON
    propositionIntake*: PropositionIntake = PropositionIntake()
      ## BYOA 5.1: the accepted propositions intake (empty = no --proposals
      ## run). Assigned after buildProofTask; the default keeps every
      ## existing construction site source-compatible.

  GateEvent* = object
    gateName*: string
    passed*: bool
    timestamp*: int64
    detail*: string

  GateReporter* {.acyclic.} = ref object
    events*: seq[GateEvent]

  ProofReport* = object
    outputJson*: string
    logLines*: seq[string]
    exitCode*: int
    emitJson*: bool
    gateEvents*: seq[GateEvent]
    orchestrationNodeReports*: seq[OrchestrationNodeReport]
    selectedUnits: seq[string]
    selectedScopeDigest: string
    runSubject: JsonNode
    canonicalRunResult*: CanonicalRunResult  ## X1 canonical boundary — authoritative execution source

  PrepareFailure* = object
    ## Prepare/pipeline refusal with its CLI outcome class preserved across
    ## the Result boundary (r7 CLI outcome contract): a document/input refusal
    ## is INVALID_INPUT (exit 3); an analysis/persistence/engine failure is
    ## INTERNAL_ERROR (exit 2). The class is fixed where the refusal is
    ## produced and projected — never re-derived at the CLI boundary.
    kind*: CliOutcome
    msg*: string

  AxiomEngine* = object
    startMono*: int64

  ## === FCIS: Pure Data Algebra (v3) ===
  ## All dependencies as values, side-effect spec as return data.
  ## No Mock needed for PBT — direct Table + tuple comparison.

  LedgerEvent* = object
    ## Pure data: one entry to be written to VSR ledger.
    ## Imperative Shell consumes this; Functional Core never touches disk.
    timestamp*: string
    vsr*: float
    vkd*: string
    verified*: int
    total*: int
    delta*: int
  ## Phase 10: Pipeline Parallelism — IR background thread context.
  ## Heap-allocated via `create(ParallelIrContext)` to bypass malebolgia's
  ## Nim 2.2 isolation check on seq/ref fields (ValidatedIrEntry contains
  ## IRFuncDef which contains IRExpr = ref object).
  ## AGENT-T: memoCache is per-worker — eliminates cross-thread global state.
  ## The worker thread reads entries and writes results back to the context.
  ParallelIrContext* = object
    entries: seq[ValidatedIrEntry]
    result: seq[IrPipelineResult]
    memoCache: Table[string, IrPipelineResult]
    subjectRoot: string  ## §2.1a: subject repo root for the canonical bound seal
                         ## (empty = internal-only path, binding fails closed)

func documentRefusal(msg: string): PrepareFailure {.raises: [].} =
  ## A preparable input was refused: registry/pin/document/overlay/carrier/
  ## target. Document-level rejection is INVALID_INPUT (exit 3).
  PrepareFailure(kind: CliOutcome.INVALID_INPUT, msg: msg)

func internalFailure(msg: string): PrepareFailure {.raises: [].} =
  ## The engine could not complete analysis, persistence, or a wave.
  PrepareFailure(kind: CliOutcome.INTERNAL_ERROR, msg: msg)

func toCliError(e: PrepareFailure): CliError {.raises: [].} =
  ## Boundary projection: the carried class becomes the process exit class.
  CliError(kind: e.kind, msg: e.msg)

proc irPipelineWorker*(ctx: ptr ParallelIrContext) {.thread, axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ctx.result = runIrPipelinesFor(ctx.entries, ctx.memoCache, subjectRepoRoot = ctx.subjectRoot)

proc resolveVaultDir*(
  taskVaultDir: string;
  env: Table[string, string]
): string {.axiomDecision(id = "DECISION-0623", reason = "Backward-compat wrapper for resolveVaultDirForWrite; defaults to write mode (build/certificates)", adr = "docs/adr/0001-fail-closed-result-type.md", introduced = "v32"), raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Backward-compat wrapper: delegates to resolveVaultDirForWrite (write mode).
  ## Callers needing the current-product-trust read path should use
  ## resolveCertificate(cvRuntimeCanonical). Reference/engineering readers
  ## use resolveCertificate(cvCanonicalRead) for src/verification/certificates.
  result = resolveVaultDirForWrite(taskVaultDir, env)

proc computeGateAssessment*(
  batchReport: BatchUapReport;
  historicalVerified: int;
  totalSourceFunctions: int;
  kernelScope: KernelScopeInfo = KernelScopeInfo()
): tuple[canonicalState: CanonicalVKDState, netNewVerified: int, ledgerEvent: LedgerEvent] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Pure: compute ASI/VSR metrics and ledger event spec.
  ## All inputs are values — no IO, no JSON, no getEnv, no stderr.
  ## PBT can call this millions of times/sec with random data.
  ## Kernel-scope verified count is derived from the batch report's node reports
  ## limited to `kernelScope.kernelSymbols`, so non-kernel verifications (e.g.
  ## `parseJson`) are excluded from the cumulative VKD numerator.
  # HARD truth only: soft truth (orchestrationInductiveValid) is excluded from
  # the cumulative VKD numerator so a solver-side candidate never reads as a
  # verified proof (#985). The helper lives in proof_gate (SSOT).
  let kernelVerified = kernelScopeVerifiedCount(
    batchReport.orchestrationReport, kernelScope.kernelSymbols)
  let validatedReport = initValidatedProofReport(batchReport.orchestrationReport, totalSourceFunctions)
    .applyAntiVacuityGate()
    .applyAntiTautologySentinel()
  let canonicalState = computeCumulativeCanonicalVkd(validatedReport, historicalVerified, kernelVerified)
  let netNewVerified = canonicalState.netVerifiedFunctions - historicalVerified

  let ledger = LedgerEvent(
    timestamp: canonicalState.timestamp,
    vsr: canonicalState.vsr,
    vkd: asString(canonicalState.vkd),
    verified: canonicalState.netVerifiedFunctions,
    total: canonicalState.totalFunctions,
    delta: netNewVerified
  )

  (canonicalState, netNewVerified, ledger)
proc buildVsrLedgerJson*(entry: LedgerEvent): JsonNode {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Pure: serialize one ledger event to JSON.
  ## Shell writes the result to disk.
  %*{
    "ts": entry.timestamp,
    "vsr": formatFloat(entry.vsr, ffDecimal, 4),
    "vkd": entry.vkd,
    "verified": entry.verified,
    "total": entry.total,
    "delta": entry.delta
  }
proc persistVsrLedger*(path: string; entry: LedgerEvent) {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Imperative Shell: write one VSR ledger entry to append-only log.
  createDir(path.parentDir)
  var f = open(path, fmAppend)
  f.writeLine($buildVsrLedgerJson(entry))
  f.close()
proc executePipeline*(
  req: UniversalPipelineRequest
): VerificationOutcome {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Canonical IoC entry point for the Universal Acceptance Pipeline.
  ## Creates a PipelineContext, runs the closure iterator with
  ## the default persona dispatch, and returns the verification result.
  let dispatch = createDefaultPipelineDispatch()
  try:
    runPipelineWithDispatch(req, dispatch)
  except CatchableError:
    VerificationOutcome(exitKind: pekFailure, error: axiomErrInconsistentState, failureMessage: "pipeline dispatch exception")
proc buildProofTask*(
  flags: AxProveFlags;
  configVaultDir: string = "";
  emitJson: bool = false
): Result[ProofTask, string] {.raises: [].} =
  ## Convert parsed CLI flags into the canonical domain task.
  ## Config values provide defaults; flags override.
  ## Boundary: int → QueueLimit conversion. 0 means unlimited.
  let queueLimit = if flags.limit > 0: capped(flags.limit.Positive)
                   else: unlimited()
  ok(ProofTask(
    limit: queueLimit,
    vaultDir: configVaultDir,
    emitJson: emitJson,
    maxRounds: 6,
    target: flags.target,
    fresh: flags.fresh
  ))
func initAxiomEngine*(startMono: int64): AxiomEngine {.raises: [].} =
  ## Pure constructor — inject the monotonic clock at the boundary.
  ## The engine carries no gas budget. A run-global pool scaled by the
  ## target/frontier node count made a unit's budget depend on the plan it
  ## executed in (canonical_execution_semantics §8.3 #4); unit budgets come
  ## solely from `initPerUnitBudget`, which reads the unit's own signals.
  AxiomEngine(startMono: startMono)
proc newGateReporter*(): GateReporter =
  GateReporter(events: @[])
proc report*(reporter: GateReporter; gateName: string; passed: bool; detail: string; timestamp: int64) =
  ## Pure report — inject monotonic clock at the boundary.
  reporter.events.add(GateEvent(
    gateName: gateName,
    passed: passed,
    timestamp: timestamp,
    detail: detail
  ))
proc collectVerifiedFuncNames*(verified: VerifiedSet; pool: InternPoolSnapshot; nodes: seq[SorterNode]): HashSet[string] {.raises: [].} =
  ## Convert the ProofVault `verifiedSet` (bitset over interned NodeId handles)
  ## into a set of bare function names matching `funcDef.name` in the IR
  ## registry. Each interned node resolves to `modulePath::functionName`; the
  ## function-name part (with any `*` export marker stripped) is what the IR
  ## pipeline compares against in selectRegistryEntries. Only nodes actually
  ## present in the current topology `nodes` are considered, guaranteeing
  ## consistency with the engine's verified frontier.
  result = initHashSet[string]()
  for node in nodes:
    let nodeIdOpt = nodeIdForSorter(pool, node.id)
    if nodeIdOpt.isSome and verified.contains(nodeIdOpt.get()):
      var funcName = node.functionName
      if funcName.endsWith("*"):
        funcName = funcName[0..^2]
      result.incl(funcName)
  


proc prepareBatchIrExecution(
    requests: seq[OrchestrationProofRequest];
    kernelScope: KernelScopeInfo;
    targetVkd: string;
    verifiedFuncs: HashSet[string];
    externalCandidates: seq[ExternalIrEntry];
    subjectRepoRoot: string;
    jrpcErrclassDomain: Option[JrpcErrclassDomain];
    capture: AttemptCapture
): tuple[irResults: seq[IrPipelineResult],
         sharedIrCache: Table[string, IrPipelineResult],
         onWritten: CertificateWriteObserver]
    {.raises: [Exception, IOEffect], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Select IR entries, run the IR worker, and promote JRPC claims.
  let irPool = selectProofCandidates(requests.len, kernelScope.kernelTotal, targetVkd, verifiedFuncs, externalCandidates, subjectRepoRoot)
  # proof-attempt budget. The pool stays authoritative for fetch, eligibility
  # and order; the executor receives the upper layer's slice of it
  # exactly what it is handed). Required keys are the request identities plus,
  # when the JRPC errclass lane is active, its P1..P13 carrier identities (the
  # conjunction is decided from all of them; the slice may not drop any).
  var requiredIrKeys = initHashSet[string]()
  for r in requests:
    let nodeStr = sorterNodeIdString(r.nodeId)
    let sep = nodeStr.find("::")
    if sep >= 0:
      let modulePath = nodeStr[0 ..< sep]
      let fnName = nodeStr[sep + 2 .. ^1]
      if modulePath.len > 0 and fnName.len > 0:
        requiredIrKeys.incl(modulePath & "::" & fnName)
  if jrpcErrclassDomain.isSome:
    let domain = jrpcErrclassDomain.get
    for i in 0 ..< domain.instances.len:
      requiredIrKeys.incl(errclassResultKey(domain, i))
  # Differential CONTROL carriers are observational, never a REQUIRED unit
  # (censusEligibilityMap records them elNoObligation): they execute beside
  # the claim scope so their expected UNSAT is OBSERVED (an unexecuted control
  # leaves the injection guard unmeasured). The claim scope slice stays the
  # fetch filter for every claim entry.
  var controlKeys = initHashSet[string]()
  for e in externalCandidates:
    if e.carrierRole == "crControl":
      controlKeys.incl(e.entry.sourcePath & "::" & e.entry.name)
  var irEntries = scopeIrEntriesToRequiredKeys(irPool, requiredIrKeys, getCurrentDir())
  if controlKeys.len > 0:
    for ce in scopeIrEntriesToRequiredKeys(irPool, controlKeys, getCurrentDir()):
      var present = false
      for existing in irEntries:
        if existing.entry.sourcePath == ce.entry.sourcePath and
            existing.entry.name == ce.entry.name and
            existing.funcDef.name == ce.funcDef.name:
          present = true
          break
      if not present:
        irEntries.add(ce)
  # Measurement is execution-scoped: only the entries actually handed to the
  # IR worker pay the main-thread parse/completeness cost. The fetch-pool
  # width is unchanged (VKD ratchet remains authoritative for fetch).
  prepareIrEntryBindings(irEntries, subjectRepoRoot)
  var onWritten: CertificateWriteObserver
  if not capture.isNil:
    for request in requests:
      capture.observeAttemptInput(sorterNodeIdString(request.nodeId), request.sourceCode, ir = false)
    for ve in irEntries:
      if ve.funcDef.name == ve.entry.name and
          ve.carrierRole != crControl:
        capture.observeAttemptInput(normalizeScopeModulePath(ve.entry.sourcePath) & "::" & ve.funcDef.name,
          ve.entry.sourceContent, ir = true)
    onWritten = proc(unitId, commitId, body, journalDigest: string) {.raises: [], gcsafe.} =
      capture.observeAttemptWrite(unitId, commitId, body, journalDigest)
  logInfo("axiom_engine", "phase-10: IR extraction — pool=" & $irPool.len &
    "/" & $runtimeAxiomRegistry.len & " requests=" & $requests.len &
    " required=" & $requiredIrKeys.len & " executed=" & $irEntries.len &
    " (limit=" & $requests.len & ")")

  let irCtx = create(ParallelIrContext)
  irCtx.entries = irEntries
  irCtx.subjectRoot = subjectRepoRoot
  var irThread: Thread[ptr ParallelIrContext]
  let irThreadStartMs = getMonoTime().ticks
  createThread(irThread, irPipelineWorker, irCtx)

  # The honest certGreen short-circuit in loop_driver.stage2Budget requires
  # the IR pipeline results (z3Sat + leanSource) to be present while the UAP
  # loop runs. Join the IR thread first so preComputedIrResults is fully
  # populated before runBatchUapOrchestration consumes it.
  joinThread(irThread)
  logStage(skSwat, "", "ir-thread window completed", elapsedMs=int((getMonoTime().ticks - irThreadStartMs) div 1_000_000))
  var irResults = irCtx.result
  # Same-run CAS-keyed IR memo cache (populated by the background worker via
  # `runIrPipelinesFor(entries, ctx.memoCache)`). Extracted by value BEFORE
  # identical ownership pattern to `irResults = irCtx.result`. Reused by the
  # S9 refactor loop to avoid recomputing IR for identical inlined funcDefs
  # (same-run deterministic-derivation memo only; never cross-invocation).
  let sharedIrCache = irCtx.memoCache
  dealloc(irCtx)
  if jrpcErrclassDomain.isSome:
    let promoted = promoteJrpcErrclassConjunction(jrpcErrclassDomain.get,
      irResults)
    let c = promoted.conjunction
    case c.outcome
    of "clDisproved":
      logWarn("axiom_engine", "jrpc-errclass C = clDisproved: P" &
        $c.disproofOrdinal & " (" & c.disproofCarrier & ") — governed unit " &
        jrpcErrclassDomain.get.symbol & " carries the replay-agreed witness")
    of "clProved":
      logInfo("axiom_engine", "jrpc-errclass C = clProved (" &
        $c.boundCount & "/" & $jrpcErrclassDomain.get.instances.len &
        " instances bound)")
    else:
      logInfo("axiom_engine", "jrpc-errclass C = UNKNOWN (" & $c.boundCount &
        "/" & $jrpcErrclassDomain.get.instances.len &
        " instances bound; no promotion)")
    irResults = promoted.results

  (irResults, sharedIrCache, onWritten)

proc logAndSyncIrBatchVault(irResults: seq[IrPipelineResult]; vaultDir: string)
    {.raises: [Exception, IOEffect], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Emit IR batch diagnostics and sync certificate entries into the manifest.
  let irBatch = irResults.toCertificateBatch()
  for cert in irBatch.certificates:
    if cert.status == psSkip or cert.status == psNoObligation:
      let note = if cert.status == psNoObligation:
        " (no obligation — nothing to prove, excluded from VKD)"
      else:
        " (expected — type not BMC-representable or loop bound unresolved)"
      logInfo("axiom_engine", "IR pipeline skip: " & cert.functionName &
        " status=" & $cert.status & " provenance=" & cert.provenance & note)
    elif cert.status != psPass:
      logError("axiom_engine", "IR pipeline FAIL: " & cert.functionName &
        " status=" & $cert.status & " provenance=" & cert.provenance)
  logInfo("axiom_engine", "phase-10: IR pipeline completed — " & irBatch.formatSummary())

  # Mirrors collectKernelSymbols normalization (axiom_pragmas_procs.nim) so
  # the manifest/certificate modulePath matches verification_scope.lock
  # kernel_symbols entries ("src/...::funcName") for VKD Set Membership.
  block vaultSync:
    proc scopeRelativeModulePath(rawPath: string): string =
      var modulePath = rawPath
      if modulePath.startsWith("src/"):
        discard
      elif modulePath.startsWith("/"):
        try:
          let rel = relativePath(modulePath, getCurrentDir(), '/')
          modulePath = if rel.startsWith("src/"): rel else: ""
        except CatchableError:
          modulePath = ""
      elif modulePath.find('/') >= 0:
        discard
      else:
        modulePath = ""
      modulePath

    let manifestPath = vaultDir / "manifest.json"
    var manifest = loadManifest(manifestPath)
    for i, cert in irBatch.certificates:
      if cert.irHash.len > 0:
        let modulePath = scopeRelativeModulePath(cert.sourceFile)
        # Status is a PURE projection of this run's stored evidence
        # (DECISION-0630): a psPass certificate may be Lean-only, dual, or
        # Z3-only. Hardcoding z3-only here demoted every canonical Lean/dual
        # acceptance to certZ3Candidate in the manifest while the emitted
        # certificate carried the true tier.
        let status = if cert.status == psPass:
                       let leanVerified =
                         i < irResults.len and irResults[i].evidence.isSome
                       let z3Passed = i < irResults.len and irResults[i].z3Sat
                       tierToStatusString(tierFromResults(z3Passed, leanVerified))
                     elif cert.status == psNoObligation: "certNoObligation"
                     elif cert.status == psFail: "certRed"
                     else: "certYellow"
        manifest.mergeResult(
          cert.functionName, modulePath, cert.irHash,
          status, $cert.solverMethod, if i < irResults.len: irResults[i].carrierName else: none(string))
    if irBatch.certificates.len > 0:
      # Single persist at the loop boundary: entries accumulate in memory via
      # mergeResult, the manifest authority proc writes exactly once per batch.
      manifest.atomicWriteManifest(manifestPath)
    logInfo("axiom_engine", "phase-13: vault manifest synced — " &
      $manifest.entries.len & " entries → " & manifestPath)

proc runBatchRefactorLoop(
    state: var SorterState;
    batchReport: var BatchUapReport;
    currentRequests: var seq[OrchestrationProofRequest];
    persistFailures: var seq[string];
    irPipelineFailures: var seq[string];
    refactorResults: var seq[RefactorResult];
    refactorTaskNames: var seq[string];
    accumulatedEvidence: var ObligationEvidence;
    task: ProofTask;
    vaultDir: string;
    topologyAnalysis: TopologyAnalysis;
    stallCount: int;
    kernelScope: KernelScopeInfo;
    targetVkd, certDir, subjectRepoRoot: string;
    workUnitIdentities: Table[string, WorkUnitIdentity];
    reuseContext: ReuseVerificationContext;
    preHydratedRows: seq[OrchestrationNodeReport];
    sharedIrCache: Table[string, IrPipelineResult];
    capture: AttemptCapture
): tuple[ok: bool, error: string]
    {.raises: [Exception, IOEffect], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Run S9 refactor cycles, flush the VFS, and update batch accumulators.
  if batchReport.refactorTasks.len > 0:
    var vfs = RefactorVfs()
    const lexInitialFuel = 6
    var lexMetric = initLexMetric(batchReport.refactorTasks.len, lexInitialFuel)
    let maxCycles = batchReport.refactorTasks.len + lexInitialFuel + 1
    for cycle in 1 .. maxCycles:
      if batchReport.refactorTasks.len == 0:
        break
      var successfulRefactors = 0
      var stateFingerprints: seq[string]
      for task in batchReport.refactorTasks:
        stateFingerprints.add(task.sourceCode)
        let execResult = executeRefactorTask(task)
        refactorResults.add(execResult)
        accumulatedEvidence = combineEvidence(accumulatedEvidence, execResult.evidence)
        refactorTaskNames.add(task.functionName)
        case execResult.status
        of rsVerified:
          inc successfulRefactors
          vfsWrite(vfs, task.modulePath, task.functionName,
            task.sourceCode, execResult.refactoredSource)
        of rsSkipped:
          discard
        of rsEscalated:
          discard

      # Evaluate lexicographic progress metric
      let verifiedInBatch = batchReport.orchestrationReport.nodeReports.countIt(
        it.status == orchestrationVerified)
      let stateHash = computeStateHash(
        batchReport.orchestrationReport.nodeReports.len,
        batchReport.refactorTasks.len,
        verifiedInBatch,
        stateFingerprints)

      var currentUnverified = 0
      for task in batchReport.refactorTasks:
        inc currentUnverified

      let verdict = lexMetric.evaluate(currentUnverified, stateHash)
      case verdict
      of lvFixedPoint:
        logInfo("axiom_engine", "refactor loop: fixed-point detected at cycle " & $cycle &
          " — " & formatMetric(lexMetric))
        break
      of lvFuelExhausted:
        logInfo("axiom_engine", "refactor loop: fuel exhausted at cycle " & $cycle &
          " — escalating " & $batchReport.refactorTasks.len & " remaining")
        break
      of lvProgressReset:
        logInfo("axiom_engine", "refactor loop: progress at cycle " & $cycle &
          " — " & formatMetric(lexMetric))
      of lvFuelBurned:
        discard
      of lvContinue:
        discard

      if successfulRefactors == 0:
        break
      if not capture.isNil:
        return (false, "cannot retain a selected attempt after a source refactor")
      vfsCommitAll(vfs)
      currentRequests = syncRequestsFromVfs(vfs, currentRequests)
      batchReport = runBatchUapOrchestration(
        state,
        currentRequests,
        vaultDir,
        topologyAnalysis = topologyAnalysis,
        maxRounds = task.maxRounds,
        stallCount = stallCount,
        # Seed the refactor loop's IR memo cache with the first call's same-run
        # CAS-keyed results so identical inlined IR funcDefs are reused instead
        # of recomputed. NOT passed via preComputedIrResults: the refactor loop
        # selects a superset (verifiedFuncs empty here), so a flat pass-through
        # would drop IR results for functions absent from the first selection.
        sharedIrMemoCache = sharedIrCache,
        kernelTotal = kernelScope.kernelTotal,
        targetVkd = targetVkd,
        fresh = task.fresh, certDir = certDir, sourceRoot = subjectRepoRoot, workUnitIdentities = workUnitIdentities, reuseContext = reuseContext,
        preHydratedRows = preHydratedRows
      )
      persistFailures &= batchReport.persistFailures
      irPipelineFailures &= batchReport.irPipelineFailures
    # Flush VFS to disk after all cycles
    if vfs.entries.len > 0:
      if not flushVfsToDisk(vfs):
        logError("axiom_engine", "VFS flush failed — refactored source may be lost")
        if existsEnv("AXIOM_STRICT_VFS"):
          raise newException(CatchableError, "CRITICAL: VFS flush failed in strict mode")
  (true, "")

proc buildBatchVerificationReport(
    batchReport: BatchUapReport;
    historicalVerified, totalSourceFunctions: int;
    kernelScope: KernelScopeInfo;
    accumulatedEvidence: ObligationEvidence;
    reporter: GateReporter;
    persistFailures, irPipelineFailures: seq[string];
    irResults: seq[IrPipelineResult];
    capture: AttemptCapture
): tuple[canonicalState: CanonicalVKDState, ledgerEvent: LedgerEvent,
          reportJson: JsonNode]
    {.raises: [Exception, IOEffect], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Compute gate assessment and build the report JSON projection.
  # Pure computation: ASI/VSR metrics + ledger event spec (no IO, no JSON)
  let (canonicalState, _, ledgerEvent) = computeGateAssessment(
    batchReport, historicalVerified, totalSourceFunctions, kernelScope)

  # IO Shell: JSON building, stderr, logging, VSR ledger
  var reportJson = jsonFromOrchestrationReport(batchReport.orchestrationReport, totalSourceFunctions)
  reportJson["refactorSummary"] = jsonRefactorSummary(batchReport.refactorTasks)
  reportJson["refactorEvidence"] = accumulatedEvidence.toCanonicalJson()
  var gateArr = newJArray()
  for ev in reporter.events:
    gateArr.add(%*{
      "gate": ev.gateName,
      "passed": ev.passed,
      "timestamp": ev.timestamp,
      "detail": ev.detail
    })
  reportJson["gates"] = gateArr
  # LEGACY-LABEL: this field was historically named "vkd" but is NOT the canonical
  # Verified Kernel Density. It is the cumulative full-function success rate
  # (netVerifiedFunctions / totalSourceFunctions over all 40 kernel functions,
  # denominator = |Kernel| = kernel_total, NOT |VKS| = 23). Canonical VKD
  # from getCanonicalVkdMetrics in report_cli.nim (Phase 3 single-canonical-wire).
  # Renamed to verifiedRatio so no user-facing output claims "vkd" here.
  reportJson["summary"]["verifiedRatio"] = %(safeParseFloat(asString(canonicalState.vkd)).getOrDefault(0.0))
  reportJson["summary"]["vsr"] = %canonicalState.vsr
  reportJson["summary"]["completionRate"] = %canonicalState.completionRate
  reportJson["summary"]["netVerifiedFunctions"] = %canonicalState.netVerifiedFunctions
  reportJson["summary"]["vacuousDemotions"] = %canonicalState.vacuousDemotions
  reportJson["summary"]["tautologyDemotions"] = %canonicalState.tautologyDemotions

  # orchestrationVerified in the final batchReport, naturally reflected in
  # canonicalState.netVerifiedFunctions. Explicit repair count for audit.
  let refactorRepairedCount = canonicalState.netVerifiedFunctions
  reportJson["summary"]["refactorRepaired"] = %refactorRepairedCount
  # v1 report document identity (Phase 5 contract): every prove output document
  # carries the schema version; report_cli rejects states with a different one.
  reportJson["schemaVersion"] = %axiomReportSchemaVersion

  # R8 persist leg: a promotable certificate whose canonical-vault promotion
  # exit code (2 = INTERNAL_ERROR), never silently swallowed. Verification
  # failures (run produced no promotable cert) keep their pre-existing exit-1
  # semantics via axProofShortcutExitCode.
  if persistFailures.len > 0:
    reportJson["persistFailed"] = %true
    reportJson["persistFailures"] = %persistFailures
    logError("axiom_engine", "PERSIST FAIL: " & $persistFailures.len &
      " promotable certificate(s) failed canonical promotion")
    for pf in persistFailures:
      logError("axiom_engine", "  - " & pf)
  else:
    reportJson["persistFailed"] = %false

  # Verification-axis observability: IR pipeline failures of kernel units are
  # here (and in the IR batch summary + ERROR logs) without coupling the exit
  reportJson["irPipelineFailures"] = %irPipelineFailures
  # Differential observation (the control half of a differential pair was
  # executed beside the claim scope): present only when a control ran.
  if batchReport.differential.len > 0:
    reportJson["differential"] = %batchReport.differential

  # Reference COPY of already-decided records (no new authority); the wave
  # loop merges these into the run's unitEvidence map and nothing here is
  # persisted beyond the display block the builder derives from it.
  # `r.evidence` is the sealed CanonicalLeanEvidence the IR pipeline sets
  # subject-bound seal; ir_pipeline_runner.nim), so its presence IS the
  # VDA-decided verified state (the loop_driver verified=true precedent). The
  # sealed evidence's identity digests ride beside it as the audit binding.
  block unitEvidenceProjection:
    var unitEvidence = newJObject()
    for r in irResults:
      let modulePath = normalizeScopeModulePath(r.modulePath)
      if not capture.isNil and r.verifiedClaim.isSome and r.carrierName.isNone:
        capture.observeAttemptClaim(modulePath & "::" & r.funcName,
          r.proofSourceSha256, r.verifiedClaim.get, r.evidence)
      if modulePath.len == 0 or r.funcName.len == 0:
        continue
      # Differential CONTROL carriers are observations, never claims: they
      # carry no claim evidence row (the claim map holds the defect half).
      if r.controlCarrier:
        continue
      let key = modulePath & "::" & r.funcName
      if unitEvidence.hasKey(key):
        continue
      var node = newJObject()
      if r.verifiedClaim.isSome:
        let c = r.verifiedClaim.get()
        node["claimId"] = %c.claimId
        node["claimOutcome"] = %($c.outcome)
        node["evidenceId"] = %c.evidenceId
        node["obligationId"] = %c.obligationId
        node["specificationId"] = %c.specificationId
      if r.evidence.isSome:
        let ev = r.evidence.get()
        node["verificationDecision"] = %verificationDecisionVerifiedSpelling
        var canonicalEvidence = %*{
          "obligationId": ev.cleObligationId(),
          "propositionHash": ev.clePropositionHash(),
          "evidenceId": ev.evidenceId(),
          "leanSourceHash": ev.cleLeanSourceHash(),
          "kaaDigest": ev.cleKaaDigest(),
          "toolchainFingerprint": ev.cleToolchainFingerprint()}
        # identity input the certificate body does not persist. The sealed
        # CLE carries it and its constructor guarantees
        # absence, never a fabricated empty string.
        let canonicalProposition = ev.cleProposition()
        if canonicalProposition.len > 0:
          canonicalEvidence["canonicalProposition"] = %canonicalProposition
        node["canonicalEvidence"] = canonicalEvidence
      elif r.verifiedClaim.isSome and r.counterExample.len > 0 and
          r.verifiedClaim.get().outcome == clDisproved:
        # Negative canonical-body lane: persistDisprovedCertificate writes the
        # claim-bound certRed body from exactly this claim + replay witness.
        # Expose the same claim/certificate identity in canonicalEvidence so
        # the CI target filter (and any downstream body selector) can name the
        # unit that actually produced a canonical body. The body/claim target
        # is the carrier identity when one is bound, else the examined name.
        let c = r.verifiedClaim.get()
        let bodyTarget = if r.carrierName.isSome and r.carrierName.get().len > 0:
                           r.carrierName.get() else: r.funcName
        node["canonicalEvidence"] = %*{
          "claimId": c.claimId,
          "claimOutcome": $c.outcome,
          "evidenceId": c.evidenceId,
          "obligationId": c.obligationId,
          "specificationId": c.specificationId,
          "policyId": c.policyId,
          "certificateTarget": modulePath & "::" & bodyTarget}
      if r.counterExample.len > 0:
        node["counterExample"] = %r.counterExample
      if node.len > 0:
        unitEvidence[key] = node
    reportJson["unitEvidenceRefs"] = unitEvidence
  (canonicalState, ledgerEvent, reportJson)

proc runBatchVerification*(
  engine: var AxiomEngine;
  task: ProofTask;
  state: var SorterState;
  requests: seq[OrchestrationProofRequest];
  topologyAnalysis: TopologyAnalysis = TopologyAnalysis();
  totalSourceFunctions: int = 0;
  historicalVerified: int = 0;
  verifiedFuncs: HashSet[string] = initHashSet[string]();
  kernelScope: KernelScopeInfo = KernelScopeInfo();
  externalCandidates: seq[ExternalIrEntry] = @[];
  jrpcErrclassDomain: Option[JrpcErrclassDomain] = none(JrpcErrclassDomain);
  subjectRepoRoot: string = "";
  targetVkd: string = ""; certDir: string = ""; workUnitIdentities: Table[string, WorkUnitIdentity] = initTable[string, WorkUnitIdentity](); reuseContext: ReuseVerificationContext = defaultReuseVerificationContext();
  preHydratedRows: seq[OrchestrationNodeReport] = @[]
): Result[ProofReport, string] {.raises: [Exception, IOEffect], axiomEffect: IOEffect, tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Full 4-layer pipeline path via batch UAP orchestrator.
  ## IO Shell: evaluates gates, delegates pure computation to computeGateAssessment.
  ## `subjectRepoRoot` is threaded to the canonical verification path (section 2.1a
  ## subject binding): the analysis root, which IS the subject root for the
  ## external flow. `targetVkd` is the section 13.1-frozen VKD baseline - read once at
  ## prepare, never re-read mid-run.
  logStage(skCliEntry, "", "ax prove started: " & $requests.len & " requests")
  let waveStartMs = getMonoTime().ticks
  let reporter = newGateReporter()

  # Gate 1: Pre-commit - quick syntax/structural validation
  let syntaxCheckPassed = requests.allIt(it.sourceCode.len > 0 and sorterNodeIdString(it.nodeId).len > 0)
  reporter.report(toDisplayName(toSemanticAlias("pre-commit")), syntaxCheckPassed, "structural validation of " & $requests.len & " requests", getMonoTime().ticks)

  # IO boundary: resolve vault dir from env + task config
  var envTable = initTable[string, string]()
  let envVaultRaw = getAxiomEnv(evProveVaultDir)
  if envVaultRaw.len > 0:
    envTable["AXIOM_PROVE_VAULT_DIR"] = envVaultRaw
  let vaultDir = resolveVaultDirForWrite(task.vaultDir, envTable)

  # Stall count: loaded from selection_state for deterministic threshold relaxation.
  var stallCount = 0
  block loadStallCount:
    # WP2-a: cache routes to stateRoot when set (subject immutability).
    let stateCacheDir = stateJoin(".axiom", "cache")
    var tmpSelState = loadSelectionState(stateCacheDir)
    stallCount = tmpSelState.stallCount

  # -- Phase 10: Pipeline Parallelism ---------------------------------
  # Extract IR registry entries on main thread (TLS-safe data extraction),
  # then spawn IR pipeline in background thread while UAP runs in foreground.
  # section 13.1 start-snapshot unification: the kernel scope and the VKD baseline
  # are the frozen prepared values (parameters) - no mid-run scope-lock or
  # baseline re-read (execution_accounting_contract.md section 13.1).
  let capture = task.attemptCapture
  let batchIr = prepareBatchIrExecution(requests, kernelScope, targetVkd,
    verifiedFuncs, externalCandidates, subjectRepoRoot, jrpcErrclassDomain,
    capture)
  var irResults = batchIr.irResults
  let sharedIrCache = batchIr.sharedIrCache
  let onWritten = batchIr.onWritten
  var currentRequests = requests
  var batchReport = runBatchUapOrchestration(
    state,
    currentRequests,
    vaultDir,
    topologyAnalysis = topologyAnalysis,
    maxRounds = task.maxRounds,
    stallCount = stallCount,
    preComputedIrResults = irResults,
    preComputedIrProvided = true,
    skipIrPipeline = false,
    kernelTotal = kernelScope.kernelTotal,
    targetVkd = targetVkd,
    fresh = task.fresh, certDir = certDir, sourceRoot = subjectRepoRoot, workUnitIdentities = workUnitIdentities, reuseContext = reuseContext,
    preHydratedRows = preHydratedRows, onWritten = onWritten
  )

  # R8 persist leg: accumulate canonical-vault promotion failures from every
  # batch pass (the refactor loop below reassigns `batchReport`, so the
  # accumulator must live here, at function scope).
  var persistFailures: seq[string] = batchReport.persistFailures
  # Same accumulator discipline for the verification-axis IR pipeline failures
  # (surfaced as report.irPipelineFailures below - never the persist axis).
  var irPipelineFailures: seq[string] = batchReport.irPipelineFailures

  logAndSyncIrBatchVault(irResults, vaultDir)

  # -- S9: Refactoring Re-verification Loop ------------------------------
  # Lexicographic Progress Metric M = <U, F> for formal termination guarantee.
  # U = unverified items, F = refinement fuel. Well-founded ordering on NxN.
  # Fixed-point detection via state hash catches pipeline state cycles.
  var refactorResults: seq[RefactorResult] = @[]
  var refactorTaskNames: seq[string] = @[]
  var accumulatedEvidence = emptyEvidence()
  let refactorOutcome = runBatchRefactorLoop(
    state, batchReport, currentRequests, persistFailures,
    irPipelineFailures, refactorResults, refactorTaskNames,
    accumulatedEvidence, task, vaultDir, topologyAnalysis, stallCount,
    kernelScope, targetVkd, certDir, subjectRepoRoot, workUnitIdentities,
    reuseContext, preHydratedRows, sharedIrCache, capture)
  if not refactorOutcome.ok:
    return err(refactorOutcome.error)
  dispatchRefactorReport(refactorResults, refactorTaskNames)

  # Gate 2: Pre-push - verification success rate
  let rawVerified = batchReport.orchestrationReport.nodeReports.countIt(it.status == orchestrationVerified)
  let inductiveCount = batchReport.orchestrationReport.nodeReports.countIt(it.status == orchestrationInductiveValid)
  let vacuousCount = batchReport.orchestrationReport.nodeReports.countIt(it.status == orchestrationVacuousContradiction)
  let verifiedCount = int(computeVerified(rawVerified, inductiveCount, vacuousCount))
  let allPassed = verifiedCount == batchReport.orchestrationReport.nodeReports.len and batchReport.orchestrationReport.nodeReports.len > 0
  reporter.report(toDisplayName(toSemanticAlias("pre-push")), allPassed, "verified " & $verifiedCount & "/" & $batchReport.orchestrationReport.nodeReports.len & " nodes (inductiveValid=" & $inductiveCount & ")", getMonoTime().ticks)

  # Gate 3: CI/CD - depth coverage. The shared gas pool is aggregate telemetry,
  # never a judgment input (section 8.3 #4): observing it here made the gate verdict
  # depend on the plan's frontier size.
  let depthCoverage = batchReport.orchestrationReport.executionStats.depthStats.len > 0
  reporter.report(toDisplayName(toSemanticAlias("ci-cd")), depthCoverage, "depthCoverage=" & $depthCoverage, getMonoTime().ticks)

  let reportParts = buildBatchVerificationReport(batchReport,
    historicalVerified, totalSourceFunctions, kernelScope,
    accumulatedEvidence, reporter, persistFailures, irPipelineFailures,
    irResults, capture)
  let canonicalState = reportParts.canonicalState
  let ledgerEvent = reportParts.ledgerEvent
  var reportJson = reportParts.reportJson

  let exitCode = if persistFailures.len > 0: CliOutcome.INTERNAL_ERROR.exitCode()
                 else: axProofShortcutExitCode(reportJson,
                   requirePerfectAsi = getAxiomEnv(evRequirePerfectAsi) == "1",
                   continueOnError = getAxiomEnv(evContinueOnError) == "1")
  # LEGACY-LABEL log: canonicalState.vkd is the cumulative full-function success
  # rate over |Kernel|=40 (netVerifiedFunctions / totalSourceFunctions), NOT
  # canonical VKD (|VKS ∩ certGreen| / |VKS| = 23, reported in metrics.vkd).
  logInfo("axiom_engine", "done: verifiedRatio=" & asString(canonicalState.vkd) & ", verified=" & $canonicalState.netVerifiedFunctions & "/" & $canonicalState.totalFunctions)
  logStage(skReport, "", "pipeline completed", elapsedMs=int((getMonoTime().ticks - waveStartMs) div 1_000_000), extra=reportJson)
  try:
    # WP2-a: VSR ledger routes to stateRoot when set.
    persistVsrLedger(stateJoin("logs", "audit", "vsr_ledger.jsonl"), ledgerEvent)
  except CatchableError as e:
    stderr.writeLine("[WARN] VSR audit ledger write failed: " & e.msg)

  ok(ProofReport(
    outputJson: renderJsonMultiline(reportJson),
    logLines: renderVerifyWorkflowProgressLines(batchReport.orchestrationReport) &
      renderRefactorSummaryLines(batchReport.refactorTasks),
    exitCode: exitCode,
    emitJson: task.emitJson,
    gateEvents: reporter.events,
    orchestrationNodeReports: batchReport.orchestrationReport.nodeReports
  ))

proc captureRunReuseContext*(repoRoot: string = ""): ReuseVerificationContext {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Current reuse-verification context (execution path). Delegates to the ONE
  ## measurement site, verification/accounting/execution_context, which the
  ## report read path uses too — so a state written by this run re-validates
  ## against a later reader on the same host by construction rather than by two
  ## copies of the same contract staying in sync. Fail-closed: a component that
  ## cannot be measured stays empty and no reuse record can match it.
  captureReuseVerificationContext(repoRoot)

proc verifyReuseArtifacts(waves: seq[JsonNode]) {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Plan 1 — condition (d) per-READ content re-verification: for every
  ## cache-hit nodeReport carrying a reuseRecord, re-read the referenced
  ## concrete artifact and recompute its SHA-256. The record is marked
  ## artifactVerified=true ONLY on an exact contentDigest match; missing
  ## file / read failure / digest mismatch → artifactVerified=false, so the
  ## reducer classifies the row fail-closed PENDING.
  for wave in waves:
    let nr = wave{"nodeReports"}
    if nr.isNil or nr.kind != JArray: continue
    for row in nr.elems:
      if row.isNil or row.kind != JObject: continue
      let record = row{"reuseRecord"}
      if record.isNil or record.kind != JObject: continue
      let artifactRef = record{"artifactRef"}.getStr("")
      if artifactRef.len == 0: continue
      var verified = false
      try:
        if fileExists(artifactRef):
          verified = sha256Hex(readFile(artifactRef)) ==
                     record{"contentDigest"}.getStr("")
      except CatchableError:
        verified = false  # fail-closed: unreadable artifact is never reusable
      record["artifactVerified"] = %verified

proc renderPersist*(
  statePath: string;
  runResult: CanonicalRunResult;
  preRun: JsonNode;
  projections: JsonNode;
  display: JsonNode = nil;
  findingEvidence: JsonNode = nil;
  freshness: JsonNode = nil;
  unitEvidenceRefs: JsonNode = nil;
  runSubject: JsonNode = nil;
  claimOutputs: JsonNode = nil;
  subjectBinding: JsonNode = nil;
  proposalsMeta: JsonNode = nil
): Result[string, string] {.raises: [CatchableError].} =
  ## State-file projection: the post-loop persist writes
  ## projection(RunResult, PreRunContext) — the last-wave document is never
  ## written to the state file (X1 canonical boundary, DEBT#458 closed).
  ## `display` = the caller's already-built per-unit display container
  ## (display v3) — the per-unit resolution itself, never a hardwired entry
  ## constant; nil = no block (never fabricated here).
  ## `findingEvidence` = the WP-B per-unit canonical evidence carrier keyed
  ## by targetSymbol (machine observations + raw quartet payload lines +
  ## subject probe identity) — a FIXED reporter-consumed interface persisted
  ## at the state document ROOT (never a display-unit key); nil = no block.
  ## `unitEvidenceRefs` = the wave loop's cross-wave keyed union
  ## (WaveOutcome.unitEvidence) — the run-scoped canonical-evidence set the
  ## Evidence Bundle v2 exporter selects from. Never a last-wave copy; nil =
  ## no block (a zero-wave run's empty union is still written as {}).
  ## `runSubject` = the measured Git commit/tree provenance for this run,
  ## persisted at the state document root; nil = not measured (never fabricated).
  let reportJson = renderLegacyReport(runResult, preRun, projections)
  if not display.isNil:
    reportJson["display"] = display
  if not findingEvidence.isNil:
    reportJson["findingEvidence"] = findingEvidence
  if not freshness.isNil:
    reportJson["freshness"] = freshness
  if not unitEvidenceRefs.isNil:
    reportJson["unitEvidenceRefs"] = unitEvidenceRefs
  if not runSubject.isNil:
    reportJson["runSubject"] = runSubject
  if not claimOutputs.isNil:
    reportJson["claimOutputs"] = claimOutputs
  ## P1/P2 provenance records (docs/spec/ci_result_contract.md): subject
  ## binding (declared claim beside measured identity) and proposals metadata
  ## (document digest + declared claim). nil = not a propositions/bound run.
  if not subjectBinding.isNil:
    reportJson["subjectBinding"] = subjectBinding
  if not proposalsMeta.isNil:
    reportJson["proposals"] = proposalsMeta
  # Additive six-axis evidence projection (issues #1750/#1753/#1745): pure
  # projection over the persisted state facts, never a verdict authority.
  reportJson["evidenceAxes"] = projectEvidenceAxes(reportJson)
  persistAxProofState(statePath, reportJson)

# DEBT#458 marker removed — canonical boundary installed (Phase X1): the wave
# loop accumulates per-wave reports; the post-loop merge no longer copies only
# the FINAL wave's summary/nodeReports/executionStats into reportJson. The
# legacy report, the state file and the TrustCommit projection are pure
# projections of (CanonicalRunResult, PreRunContext) — see run_accounting.nim.

proc runCrossValidation(processedLimit: int): JsonNode {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Phase 1E: cross-validate IR → SMT and IR → Lean structural consistency.
  ## Fail-open: logs status but does not block the pipeline.
  ## Scope: only cross-validate entries that were processed by the IR pipeline
  ## (bounded by the MERGED request count across waves), not the entire
  ## registry. Matches the selection criteria in selectRegistryEntries.
  logInfo("axiom_engine", "cross-validation: running IR consistency check (scope=" & $processedLimit & ")...")
  if runtimeAxiomRegistry.len == 0:
    logInfo("axiom_engine", "cross-validation: no axioms registered (empty registry)")
    return %*{"consistent": true, "functionCount": 0}

  var allConsistent = true
  var checkedCount = 0
  var consistentCount = 0
  var vacuousCount = 0
  for entry in runtimeAxiomRegistry:
    # Stop once we've checked as many valid entries as the IR pipeline processed.
    # This mirrors selectRegistryEntries(limit) in loop_driver.nim.
    if checkedCount >= processedLimit:
      break
    let funcDef = deserializeIRFuncDef(entry.irSerialized)
    # Sentinel check: empty name means deserialization failed — skip without counting
    if funcDef.name.len == 0:
      continue
    let cvResult = crossValidate(funcDef)
    inc checkedCount
    if cvResult.consistent:
      # Both representations produced and structurally consistent.
      inc consistentCount
      logInfo("axiom_engine", "[axiom_engine] cross-validated: " & entry.name &
                       " digest=" & cvResult.irDigest)
    elif cvResult.z3Result.len == 0:
      # Vacuous: irToSmtScript returns "" when there are no postconditions
      # (or the entry is BMC-unverifiable), so no verification actually ran.
      # This is not a consistency failure — report at INFO, not ERROR.
      inc vacuousCount
      logInfo("axiom_engine", "[axiom_engine] cross-validation skipped (vacuous — no postconditions): " &
                       entry.name & " digest=" & cvResult.irDigest)
    elif cvResult.leanResult.len == 0:
      # SMT produced but Lean produced no output — nothing to compare against.
      inc vacuousCount
      logInfo("axiom_engine", "[axiom_engine] cross-validation skipped (no lean output): " &
                       entry.name & " digest=" & cvResult.irDigest)
    else:
      # Both representations produced but structurally inconsistent — genuine failure.
      allConsistent = false
      logError("axiom_engine", "[axiom_engine] CROSS-VALIDATION FAILED: " & entry.name &
                       " digest=" & cvResult.irDigest)
  %*{"consistent": allConsistent, "functionCount": runtimeAxiomRegistry.len,
    "checked": checkedCount, "consistentCount": consistentCount,
    "vacuous": vacuousCount, "scope": processedLimit}

proc runLeanVerifyBlock(): tuple[json: JsonNode, errMsg: string] {.raises: [Exception, IOEffect], axiomEffect: IOEffect, tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Phase 3B: Verify proofs/ compiles cleanly via an isolated lake build.
  ## sorry → hard fail (certRed); build failure → hard fail. WP2-a skips this
  ## entirely in external subject mode, where there is no proofs/ directory.
  logInfo("axiom_engine", "lean-verify: running sandbox verification of proofs/...")
  let leanVerifyStartMs = getMonoTime().ticks
  let leanResult = runLeanVerify()
  let leanVerifyElapsedMs = int((getMonoTime().ticks - leanVerifyStartMs) div 1_000_000)
  logStage(skReport, "", "lean-verify completed", elapsedMs=leanVerifyElapsedMs)

  for line in leanResult.logLines:
    logInfo("axiom_engine", line)

  # Hard fail on sorry — proofs with sorry are invalid certificates
  if leanResult.sorryFound:
    return (nil, "lean-verify: HARD FAIL — sorry found in proofs/ directory. " &
      "All proofs must be fully verified (no sorry allowed).")

  # Hard fail on sandbox/build errors — proofs must compile
  if not leanResult.success and leanResult.exitCode != 0:
    return (nil, "lean-verify: FAIL — lake build failed (exit code: " & $leanResult.exitCode & "). " &
      "Fix Lean compilation errors before running ax prove.")

  (%*{
    "success": leanResult.success,
    "sorryFound": leanResult.sorryFound,
    "exitCode": leanResult.exitCode,
    "axiomsUsed": leanResult.axiomsUsed.len
  }, "")

proc resolveLeanVerifyJson(): Result[JsonNode, string] {.
    raises: [Exception, IOEffect], axiomEffect: IOEffect,
    tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## WP2-a: external subject mode has no proofs/ directory, so the block is
  ## skipped and the projection carries `nil`. Kept out of runProofPipeline so
  ## its decision tree stays within the architecture SLOC bound.
  if externalSubjectMode:
    return ok(nil)
  let (lvJson, lvErr) = runLeanVerifyBlock()
  if lvErr.len > 0:
    return err(lvErr)
  ok(lvJson)


func d2ForbidPredicate(cVar: IRExpr; domain: TomlD2AgentOverlayDomain): IRExpr {.
    raises: [].} =
  ## The adopted forbid set as constructed IR:
  ## (<v> <= low) or ((midLo <= <v>) and (<v> <= midHi)) or (<v> == eq).
  irOr(
    irOr(
      irLe(cVar, irLit(domain.forbidLow)),
      irAnd(irGe(cVar, irLit(domain.forbidMidLo)),
        irLe(cVar, irLit(domain.forbidMidHi)))),
    irEq(cVar, irLit(domain.forbidEq)))

func d2GatePredicate(cVar: IRExpr; gates: seq[int64]): IRExpr {.raises: [].} =
  ## The defect gate as constructed IR: the left-associated or-chain of the
  ## four equality members, in the overlay's stated order.
  var body = irEq(cVar, irLit(gates[0]))
  for i in 1 ..< gates.len:
    body = irOr(body, irEq(cVar, irLit(gates[i])))
  body

func d2DomainPreconditions(cVar: IRExpr; domain: TomlD2AgentOverlayDomain):
    seq[IRExpr] {.raises: [].} =
  ## The adopted domain D as conjuncts: both bounds plus the structural
  ## exclusions (each an inequality over the byte variable).
  result = @[irGe(cVar, irLit(domain.domainLower)),
             irLe(cVar, irLit(domain.domainBound))]
  for e in domain.exclusions:
    result.add(irNot(irEq(cVar, irLit(e))))


proc probeSubjectIdentity*(sourceRoot: string;
    entryRaw: JsonNode): BugVerdictSubjectIdentity {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## §2.4d subject probe — the exact-commit binding inputs: `git -C
  ## <sourceRoot> rev-parse HEAD` + sha256 of the overlay module bytes. Any
  ## failure fails closed (probeOk=false ⇒ scope commitUnverifiable ⇒ the
  ## display block is absent — never Unknown, never fabricated). The module
  ## path reads the entry's subject pin node (`subject ?:
  ## adoption.subject` — the sidecar pins under its adoption record), one
  ## node, no second semantic source; a nil entry — or one naming no
  ## subject module — fails closed exactly as an absent document did.
  var probe = BugVerdictSubjectIdentity(probeOk: false)
  let subject = displaySubjectNode(entryRaw)
  if subject.isNil:
    return probe
  let modulePath = subject{"module"}.getStr("")
  if modulePath.len == 0:
    return probe
  let (headOut, headCode) = execCmdEx(
    "git -C " & quoteShell(sourceRoot) & " rev-parse HEAD",
    {poStdErrToStdOut, poUsePath})
  if headCode == 0:
    let commit = headOut.strip()
    if commit.len == 40 and commit.count({'0'..'9', 'a'..'f'}) == 40:
      probe.commit = commit
  try:
    probe.blob = sha256Hex(readFile(sourceRoot / modulePath))
  except CatchableError:
    probe.blob = ""  # fail-closed: an unreadable module can never blob-match
  probe.probeOk = probe.commit.len == 40
  probe

proc collectDisplayGrounds(specId: string; overlay: JsonNode):
    tuple[grounds: JsonNode; rawDigest: string; assessment: GroundsAssessment] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The attribution leg (§2.2): the committed grounds record for the
  ## overlay's specId, its raw digest, and the derived assessment.
  ## Absent/unreadable records stay fail-closed ("grounds: absent" /
  ## unverified) — never fabricated.
  # Runtime root resolution (the S2b seam `findRepoRootStrict`, productization
  # contract §1b): the release bundle carries data/bug_attribution under its
  # own root, and a tree-external bundle binary must resolve ITS records — the
  # former compile-time `repoRootConst()` join baked the build machine's path
  # into the binary. An unresolvable root leaves grounds unread — the same
  # fail-closed "absent / unverified" posture as a missing record (never
  # fabricated).
  var groundsPath = ""
  let rootRes = findRepoRootStrict()
  if rootRes.isOk():
    groundsPath = rootRes.get / "data" / "bug_attribution" / (specId & ".json")
  var grounds: JsonNode = nil
  var rawDigest = ""
  let groundsOpt = if groundsPath.len > 0: readJsonFile(groundsPath)
                   else: none(JsonNode)
  if groundsOpt.isSome:
    grounds = groundsOpt.get
    try:
      rawDigest = sha256Hex(readFile(groundsPath))
    except CatchableError:
      rawDigest = ""  # fail-closed: an unreadable record is unverified
  let assessment = if grounds.isNil:
    GroundsAssessment(validationReason: "grounds: absent")
  else:
    assessGrounds(grounds, overlay)
  (grounds, rawDigest, assessment)

proc collectUnitQuartet(runResult: CanonicalRunResult; unitEvidence: JsonNode;
    targetSymbol: string): tuple[rowStatus: string; claimOutcome: string;
    quartetComplete: bool; quartetPayloadDigest: string;
    quartetLines: seq[string]; verificationDecision: string] {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ── §2.4d unit-scoped conjunction — the governed unit's own records ──
  ## The selected observed row's status, that unit's claim outcome, and the
  ## §2.2 shared quartet grouped from the verbatim payload lines (① subject
  ## binding ② exact input ③ violated conjunct ④ replay); fail-closed: any
  ## missing element never completes the premise. The digest binds the raw
  ## quartet payload; `quartetLines` carries the verbatim payload lines as
  ## the persistence carrier (findingEvidence) — one producer, no
  ## re-derivation elsewhere. `verificationDecision` is the unit's serialized
  ## §2.1 vdVerified conjunct observation (the CanonicalLeanEvidence-backed
  ## spelling — DEBT#531): consumed verbatim, never re-derived here.
  var rowStatus = ""
  for row in runResult.executionEvidence.observedRows:
    if row{"nodeId"}.getStr("") == targetSymbol:
      rowStatus = row{"status"}.getStr("")
      break
  var claimOutcome = ""
  var verificationDecision = ""
  var quartetLines: seq[string] = @[]
  let unitNode = unitEvidence{targetSymbol}
  if not unitNode.isNil and unitNode.kind == JObject:
    claimOutcome = unitNode{"claimOutcome"}.getStr("")
    verificationDecision = unitNode{"verificationDecision"}.getStr("")
    let ceNode = unitNode{"counterExample"}
    if not ceNode.isNil and ceNode.kind == JArray:
      for line in ceNode:
        if line.kind == JString:
          quartetLines.add(line.getStr())
  var g1, g2, g3, g4: seq[string] = @[]
  for line in quartetLines:
    if line.startsWith("replay.subjectGitRef=") or
        line.startsWith("replay.moduleSha256=") or
        line.startsWith("replay.treeMerkle="):
      g1.add(line)
    elif line.startsWith("input."):
      g2.add(line)
    elif line.startsWith("propertyViolated="):
      g3.add(line)
    elif line.startsWith("replay."):
      g4.add(line)
  let quartetComplete = g1.len > 0 and g2.len > 0 and g3.len > 0 and g4.len > 0
  let quartetPayloadDigest =
    if quartetLines.len > 0: sha256Hex(quartetLines.join("\n")) else: ""
  (rowStatus, claimOutcome, quartetComplete, quartetPayloadDigest, quartetLines,
    verificationDecision)

func machineEstablishedOf(unitLeg: tuple[rowStatus: string; claimOutcome: string;
    quartetComplete: bool; quartetPayloadDigest: string;
    quartetLines: seq[string]; verificationDecision: string]): bool {.
    raises: [].} =
  ## The §2.4d unit-scoped machine conjunction — ONE definition shared by
  ## buildDisplayInput (RULE-axis premise) and the findingEvidence
  ## persistence (appendDisplayAndPersist). rowStatus is a RULE-axis premise
  ## only: it is never a fallback conjunct of the §2.2 proposition verdict.
  unitLeg.rowStatus == "failed" and unitLeg.claimOutcome == "clDisproved" and
    unitLeg.quartetComplete

proc buildDisplayInput(runResult: CanonicalRunResult;
    probe: BugVerdictSubjectIdentity; overlay: JsonNode; specId: string;
    targetSymbol: string; scopeStatus: string; ownership: JsonNode;
    specRelPath: string;
    groundsLeg: tuple[grounds: JsonNode; rawDigest: string;
      assessment: GroundsAssessment];
    unitLeg: tuple[rowStatus: string; claimOutcome: string;
      quartetComplete: bool; quartetPayloadDigest: string;
      quartetLines: seq[string]; verificationDecision: string]):
    BugVerdictDisplayInput {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Machine spellings + field assembly — PROJECTED from the decided outcome
  ## (never literals of the guarded vocabulary written to guarded keys; these
  ## ride only inside the display-owned machineTuple/digest and the display
  ## namespace). `machineEstablished` is the §2.4d UNIT-scoped conjunction
  ## (replaces the retired run-scoped premise): the governed unit's row
  ## supports a violation, that unit's claim disproved, and that unit's
  ## quartet record complete. `specRelPath` is the unit's adoptedSpecRef
  ## registry document identity — bound into the display input digest. The
  ## unit's quartet observation rides the carrier (quartetComplete feeds
  ## propositionVerdictOf's §2.2 conjunct; quartetLines is the persistence
  ## carrier, never a digest input — quartetPayloadDigest binds the payload).
  ## The unit's serialized verification decision (§2.1's vdVerified conjunct,
  ## DEBT#531) rides the machineTuple beside the run verdict — digest-bound
  ## and co-displayed, consumed by propositionVerdictOf's positive
  ## conjunction, never re-derived here.
  let verdictSpelling = $runResult.runOutcome.verdict
  let recordComplete = runResult.runOutcome.planComplete and
    runResult.runOutcome.executionComplete and
    runResult.runOutcome.verificationComplete
  let machineTuple = %*{
    "verdict": verdictSpelling,
    "basis": $runResult.runOutcome.basis,
    "recordComplete": recordComplete,
    "verificationDecision": unitLeg.verificationDecision}
  BugVerdictDisplayInput(
    machineEstablished: machineEstablishedOf(unitLeg),
    machineTuple: machineTuple,
    ruleId: overlay{"ruleId"}.getStr(""),
    ownership: ownership,
    groundsRefs: (if groundsLeg.grounds.isNil: @[]
      else: groundsRefEntries(groundsLeg.grounds)),
    groundsRawDigest: groundsLeg.rawDigest,
    assessment: groundsLeg.assessment,
    targetSymbol: targetSymbol,
    rowStatus: unitLeg.rowStatus,
    scopeStatus: scopeStatus,
    claimOutcome: unitLeg.claimOutcome,
    quartetPayloadDigest: unitLeg.quartetPayloadDigest,
    quartetComplete: unitLeg.quartetComplete,
    quartetLines: unitLeg.quartetLines,
    subjectCommit: probe.commit,
    subjectBlob: probe.blob,
    specId: specId,
    specRelPath: specRelPath)

proc buildBugVerdictDisplayJson*(runResult: CanonicalRunResult;
    unitEvidence: JsonNode; probe: BugVerdictSubjectIdentity;
    entryRaw: JsonNode; specRelPath: string; specId: string;
    targetSymbol: string): JsonNode {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The per-UNIT builder (display v3, glossary §2.4d): ONE adopted
  ## governed unit's display block. The caller supplies the unit's adopted
  ## overlay identity — `entryRaw` (the registry entry's own raw node, one
  ## authority, no second file read), its `specRelPath`/`specId`, and the
  ## `targetSymbol` (`modulePath::funcName`, the unit-evidence row key) —
  ## so this proc recomputes no dispatch priority and hardwires no lane
  ## document. A nil node, an identity disagreement between the caller's
  ## resolution and the document, or a missing commit pin ⇒ nil block
  ## (never fabricated). Scope table: any commit/blob binding unmet ⇒ nil
  ## block (not-applicable — block absence is never Unknown). Display
  ## labels only (namespaced "display" key); never writes a guarded
  ## outcome key.
  if entryRaw.isNil:
    return nil
  if specRelPath.len == 0 or specId.len == 0 or targetSymbol.len == 0:
    return nil
  let overlay = entryRaw
  # The caller's per-unit resolution must name THIS document (fail-closed:
  # a disagreement means the adopted identity and the raw authority
  # diverged — the display never fabricates).
  if overlay{"specId"}.getStr("") != specId:
    return nil
  # §2.4d scope — the structured subject pin (`subject ?: adoption.subject`);
  # an absent pin ⇒ fail-closed (the exact-commit binding is unmet).
  let subject = displaySubjectNode(overlay)
  if subject.isNil:
    return nil
  let pinnedCommit = subject{"commit"}.getStr("")
  if pinnedCommit.len != 40:
    return nil
  let scopeStatus = classifySubjectScope(pinnedCommit,
    subject{"blobSha256"}.getStr(""), probe)
  if scopeStatus != scopeVerifiedMatch:
    return nil
  let ownership = if overlay{"claimOwnership"}.isNil:
    unrecordedOwnership()
  else:
    overlay{"claimOwnership"}.copy()
  let groundsLeg = collectDisplayGrounds(specId, overlay)
  let unitLeg = collectUnitQuartet(runResult, unitEvidence, targetSymbol)
  let input = buildDisplayInput(runResult, probe, overlay, specId,
    targetSymbol, scopeStatus, ownership, specRelPath, groundsLeg, unitLeg)
  displayToJson(displayBugVerdict(input))

proc buildBugVerdictDisplayJson*(runResult: CanonicalRunResult;
    unitEvidence: JsonNode; probe: BugVerdictSubjectIdentity;
    entry: RegistryEntry): JsonNode {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## §2.8 per-ENTRY seam for callers OUTSIDE a prepared run (the bug-verdict
  ## display suite): the per-unit resolution over ONE registry entry's
  ## governed units (envelope `governedModule::symbol` — the same
  ## extractGoverned shapes the loader derives). Each governed unit goes
  ## through the per-UNIT builder with the entry's own raw node and
  ## identities; the v3 units container carries every block that passed the
  ## scope gate. No in-scope unit ⇒ nil container (never fabricated).
  var units: seq[JsonNode] = @[]
  for symbol in entry.governedSymbols:
    let unitKey = entry.governedModule & "::" & symbol
    let unitBlock = buildBugVerdictDisplayJson(runResult, unitEvidence,
      probe, entry.raw, entry.specRelPath, entry.specId, unitKey)
    if not unitBlock.isNil:
      units.add(unitBlock)
  if units.len == 0:
    return nil
  displayContainerJson(units)


func collectFreeNames(e: IRExpr; bound: HashSet[string]): seq[string] {.
    raises: [].} =
  ## Free variable names the tree references that `bound` does not cover —
  ## deduplicated and sorted, so the result never depends on traversal
  ## randomness. A let-binding covers its own continuation, not its value.
  var acc: seq[string]
  func walk(e: IRExpr; bound: HashSet[string]) =
    if e == nil: return
    case e.kind
    of irVar:
      if e.varName notin bound and e.varName notin acc:
        acc.add(e.varName)
    of irLet:
      walk(e.letVal, bound)
      var innerBound = bound
      innerBound.incl(e.letName)
      walk(e.letBody, innerBound)
    of irIf:
      walk(e.ifCond, bound); walk(e.ifThen, bound); walk(e.ifElse, bound)
    of irCase:
      walk(e.caseScrutinee, bound)
      for br in e.caseBranches: walk(br.body, bound)
      walk(e.caseDefault, bound)
    of irCall:
      for a in e.callArgs: walk(a, bound)
    of irBinOp:
      walk(e.binLhs, bound); walk(e.binRhs, bound)
    of irUnaryOp:
      walk(e.unaryArg, bound)
    of irRecCall:
      for a in e.recArgs: walk(a, bound)
    of irLoop:
      for i in e.loopInits: walk(i, bound)
      walk(e.loopCond, bound); walk(e.loopStep, bound); walk(e.loopBody, bound)
      for inv in e.loopInvariants: walk(inv, bound)
      walk(e.loopVariant, bound)
    of irCast:
      walk(e.castExpr, bound)
    of irLit, irFloatLit, irStringLit:
      discard
  walk(e, bound)
  acc.sort()
  result = acc

func cloneIRExpr(e: IRExpr): IRExpr {.raises: [].}
  ## Structural clone of an expression tree: composite nodes rebuilt fresh,
  ## leaves and type descriptors shared immutable metadata.

func substituteParamUse(e: IRExpr; target: string; replacement: IRExpr;
                        splices: var int): IRExpr {.raises: [].} =
  ## β-substitution with node cloning: every irVar naming `target` becomes a
  ## fresh structural clone of `replacement` — one clone per splice site,
  ## because IRExpr is a ref and one node shared between two parents would
  ## alias them. Every other node is rebuilt with substituted children;
  ## `typ`/`varType` and type descriptors are shared immutable metadata.
  ## nil optional children stay nil.
  if e == nil: return nil
  case e.kind
  of irVar:
    if e.varName == target:
      inc splices
      cloneIRExpr(replacement)
    else:
      e
  of irLit, irFloatLit, irStringLit:
    e
  of irLet:
    IRExpr(typ: e.typ, kind: irLet, letName: e.letName,
      letVal: substituteParamUse(e.letVal, target, replacement, splices),
      letBody: substituteParamUse(e.letBody, target, replacement, splices),
      isCompileTime: e.isCompileTime)
  of irIf:
    IRExpr(typ: e.typ, kind: irIf,
      ifCond: substituteParamUse(e.ifCond, target, replacement, splices),
      ifThen: substituteParamUse(e.ifThen, target, replacement, splices),
      ifElse: substituteParamUse(e.ifElse, target, replacement, splices))
  of irCase:
    var branches: seq[CaseBranch] = @[]
    for br in e.caseBranches:
      branches.add(CaseBranch(pattern: br.pattern,
        body: substituteParamUse(br.body, target, replacement, splices)))
    IRExpr(typ: e.typ, kind: irCase,
      caseScrutinee: substituteParamUse(e.caseScrutinee, target, replacement, splices),
      caseBranches: branches,
      caseDefault: substituteParamUse(e.caseDefault, target, replacement, splices))
  of irCall:
    var args: seq[IRExpr] = @[]
    for a in e.callArgs:
      args.add(substituteParamUse(a, target, replacement, splices))
    IRExpr(typ: e.typ, kind: irCall, callName: e.callName, callArgs: args)
  of irBinOp:
    IRExpr(typ: e.typ, kind: irBinOp, binOp: e.binOp,
      binLhs: substituteParamUse(e.binLhs, target, replacement, splices),
      binRhs: substituteParamUse(e.binRhs, target, replacement, splices))
  of irUnaryOp:
    IRExpr(typ: e.typ, kind: irUnaryOp, unaryOp: e.unaryOp,
      unaryArg: substituteParamUse(e.unaryArg, target, replacement, splices))
  of irRecCall:
    var args: seq[IRExpr] = @[]
    for a in e.recArgs:
      args.add(substituteParamUse(a, target, replacement, splices))
    IRExpr(typ: e.typ, kind: irRecCall, recArgs: args)
  of irLoop:
    var inits: seq[IRExpr] = @[]
    for i in e.loopInits:
      inits.add(substituteParamUse(i, target, replacement, splices))
    var invariants: seq[IRExpr] = @[]
    for inv in e.loopInvariants:
      invariants.add(substituteParamUse(inv, target, replacement, splices))
    IRExpr(typ: e.typ, kind: irLoop, loopKind: e.loopKind,
      loopVars: e.loopVars, loopInits: inits,
      loopCond: substituteParamUse(e.loopCond, target, replacement, splices),
      loopStep: substituteParamUse(e.loopStep, target, replacement, splices),
      loopBody: substituteParamUse(e.loopBody, target, replacement, splices),
      loopInvariants: invariants,
      loopVariant: substituteParamUse(e.loopVariant, target, replacement, splices))
  of irCast:
    IRExpr(typ: e.typ, kind: irCast,
      castExpr: substituteParamUse(e.castExpr, target, replacement, splices),
      castFrom: e.castFrom, castTo: e.castTo)

func cloneIRExpr(e: IRExpr): IRExpr {.raises: [].} =
  ## The sentinel target cannot name any irVar, so no splice fires and the
  ## replacement argument is never dereferenced.
  var splices = 0
  substituteParamUse(e, "\x00no-splice", nil, splices)

const JrpcErrclassModelRule = "jrpc-errclass-model-v1"
  ## The derivation-digest rule identity for the parse-bound components
  ## (the d2/bv lane's model-v1 naming shape).

proc synthesizeJrpcErrclassCandidates*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: JrpcErrclassDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4 for the jrpc-errclass overlay
  ## (docs/spec/jrpc_errcode_class_binding_contract.md): ONE carrier per
  ## pinned boundary instance (FREEZE §6) over the ADOPTED MODEL irIf chain.
  ## The carrier body IS the model (constructed IR — the subject body is
  ## never materialized, FREEZE §2); pre = `code == <c>`, post =
  ## `result == <tag>` β-spliced onto the model exactly once. The replay
  ## binding stamps the CLOSED template registry's errors-class-v1 body with
  ## the module pin and the `<tags>` of-matrix block (single source: the
  ## mapping) — post-stamp validation is fail-closed.
  ##
  ## ok(true)  → the defect carrier (document instance 1) recorded and
  ##             census-eligible (the gate may pass; the control carriers
  ##             ride under their own names);
  ## ok(false) → carriers recorded and excluded (honest census outcome);
  ## err       → no carriers could be produced, so the examined symbol falls
  ##             back to its own census record.
  # One carrier set per subject module per run: a second gate hit (no
  # --target) or a routed carrier target must not duplicate the carriers.
  var carrierNames: seq[string] = @[]
  for i in 0 ..< domain.instances.len:
    carrierNames.add(errclassCarrierName(domain, i))
  for existing in census.records:
    if existing.modulePath == modulePath and existing.functionName in carrierNames:
      logInfo("axiom_engine",
        "json-rpc errclass carriers already recorded — dedupe skip: " &
        examinedFn & " in " & modulePath)
      return ok(false)
  # The subject module bytes ride on the entries (§2.1a binding inputs); the
  # carriers themselves are constructed IR and never materialize subject
  # symbols.
  let moduleBytesOpt = resolver(modulePath)
  if moduleBytesOpt.isNone or moduleBytesOpt.get.len == 0:
    return err("overlay subject module bytes unavailable: " & modulePath)
  let moduleBytes = moduleBytesOpt.get
  # The closed-template-registry body (VS-2 §1.5 — fail-closed on an unknown
  # id; the lane's id is engine-owned, so an err here is an engine defect,
  # never spec text).
  let harnessTemplate = replayTemplate(JrpcErrclassReplayTemplateId)
  if harnessTemplate.isErr:
    return err(harnessTemplate.error)
  # Stamp the module pin and the of-matrix block (the adopted mapping is
  # the single source of the discriminants); post-stamp fail-closed checks:
  # no unstamped placeholder may survive (<lit> stays — the renderer owns
  # it and stamps the model's pinned code at replay time).
  let tagsBlock = errclassTagMatrixBlock(domain)
  if tagsBlock.len == 0:
    return err("errclass tag matrix block unavailable (no base class entry)")
  let stamped = harnessTemplate.get
    .replace(ReplayModulePlaceholder, domain.importModule)
    .replace(ReplayTagMatrixPlaceholder, tagsBlock)
  if stamped.contains(ReplayModulePlaceholder) or
      stamped.contains(ReplayTagMatrixPlaceholder):
    return err("errclass replay template stamping left a placeholder unresolved")
  if stamped.count(ReplayValuePlaceholder) != 1:
    return err("errclass replay template must carry exactly one " &
      ReplayValuePlaceholder & " slot after stamping")
  let model = errclassClassifyModel(domain)

  proc makeCarrier(carrierName: string; inst: JrpcErrclassInstance;
      derivationRule: string): Result[ExternalIrEntry, string] {.raises: [].} =
    ## One carrier: the adopted model body, the instance pre, the
    ## expected-tag claim β-spliced to the `result` slot exactly once. The
    ## provenance stamp is honest by construction: the carrier is a
    ## constructed IR ADOPTED MODEL (never an extraction — the EA legs stay
    ## empty and the canonical binding uses the constructed-model mode
    ## §2.1a-4), plus the deterministic derivation digest, plus the stamped
    ## replay harness template that observes the ORIGINAL constructor.
    var composite = IRFuncDef(
      name: carrierName,
      params: @[IRFuncParam(name: "code", ty: irTypeBitVec64())],
      retType: irTypeBitVec64(),
      body: cloneIRExpr(model))
    composite.preConditions = @[cloneIRExpr(inst.pre)]
    # THE ADOPTED INSTANCE OBLIGATION (FREEZE §6):
    #   code == <c> -> model[code := body] == <expected tag>
    # The result slot receives a β-spliced clone of the model — exactly one
    # splice, fail-closed — so the proposition's free variables are exactly
    # the value parameter (the C_out composite's result-splice pattern).
    var rSplices = 0
    let claim = substituteParamUse(cloneIRExpr(inst.post), "result",
      composite.body, rSplices)
    if rSplices != 1:
      return err("β-splice: the " & carrierName &
        " claim's result slot did not splice exactly once (" & $rSplices & ")")
    # Fail-closed free-variable guard: the spliced proposition must
    # reference nothing beyond the value parameter.
    var claimFree = initHashSet[string]()
    claimFree.incl("code")
    let unbound = collectFreeNames(claim, claimFree)
    if unbound.len > 0:
      return err("errclass claim references unbound name(s): " &
        unbound.join(", "))
    composite.postConditions = @[claim]
    # Lean renders the def-application form, not the β-spliced body: the
    # theorem then references the carrier constant, so renderLeanForFuncDef
    # emits `unfold <carrier>; omega` instead of treating the inline if-chain
    # as an opaque atom. Measured in Phase 0.5: spliced form fails 13/13 with
    # sorryAx; def-application form closes 13/13 within the axiom allowlist.
    # postConditions stays the β-spliced claim (SMT/obligation identity).
    composite.leanPostConditions = @[cloneIRExpr(inst.post)]
    # Constructed-IR completeness bits: nothing was translated — the carrier
    # is built directly in IR from the adopted mapping, so every region it
    # carries is fully spelled by construction. The renderers and the
    # solver re-decide downstream, fail-closed, exactly as for the
    # predecessor overlays' spliced claims.
    composite.translationLossFree = true
    composite.bindingUniverseComplete = true
    composite.propositionRegionLossFree = true
    composite.lossOutsideBindingRegions = false
    # WP4-j.4 pattern: the completeness evidence artifact is keyed by the
    # same digest scheme the runner cache hashes (serializeIRFuncDef of the
    # delivered funcDef), so the pipeline's evidence lookup finds this
    # carrier the same way it finds materialized singles.
    let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
    let completenessEvidence = CompletenessEvidence(
      translationLossFree: composite.translationLossFree,
      bindingUniverseComplete: composite.bindingUniverseComplete,
      opaqueExpansionStatus: "none",
      sourceBindingCount: composite.params.len,
      irBindingCount: collectLetNames(composite.body).len + composite.params.len)
    saveEvidenceArtifact(irDigest, completenessEvidence)
    # Phase 1A dual-write: authenticated strict sibling at the same anchor
    # (fail-closed — an unmeasured capture keeps the legacy-only generation).
    discard saveCompletenessEvidenceDual(irDigest, composite,
      measureCompletenessSourceCapture(subjectRepoRoot, modulePath, moduleBytes),
      completenessEvidence)
    let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
      functionName: carrierName)
    var entry = synthesizeExternalEntry(symRef, composite, moduleBytes)
    # The overlay DECLARES an obligation (pre AND post are present): the
    # no-obligation scope contract treats expectedObligation=true with zero
    # derived obligations as a scope mismatch (fail), never a silent no-op.
    entry.expectedObligation = true
    # §2.1a single-origin claim-carrier measurement: the carrier name never
    # appears in the subject source, so name correspondence cannot apply;
    # the derivation digest folds the rule identity and the instance
    # ordinal, and the parse-bound components carry the stamped replay
    # harness template (SubjectParseBoundComponents.replayHarnessTemplate —
    # the only field the replay path consumes).
    # §2.1a-4 constructed-model binding: the carrier is NOT an extraction —
    # the model was built from the adopted mapping, so the parse-bound set
    # records the three adoption digests (source/generator/adoption) and the
    # digest of THIS carrier. The binding site re-measures the body digest and
    # refuses a mismatch: only the byte-identical constructed model is sealed.
    var parseBound = measureConstructedModelParseBoundComponents(
      moduleBytes, domain.symbol, domain.sourceDigest, domain.generatorDigest,
      domain.adoptionDigest, derivationRule)
    parseBound.constructedModelBodyDigest =
      sha256Hex(serializeIRFuncDef(composite))
    parseBound.replayHarnessTemplate = stamped
    ok(ExternalIrEntry(entry: entry, funcDef: composite, parseBound: parseBound))

  var records: seq[CandidateCensusRecord] = @[]
  var entries: seq[ExternalIrEntry] = @[]
  for i, inst in domain.instances:
    let derivationRule = JrpcErrclassModelRule & "|rule=" & domain.ruleId &
      "|inst=" & $(i + 1)
    let carrierRes = makeCarrier(errclassCarrierName(domain, i), inst,
      derivationRule)
    if carrierRes.isErr:
      return err(carrierRes.error)
    var record = classifyCandidateForCensus(carrierRes.get.entry,
      carrierRes.get.funcDef)
    # Instance 1 is the claim carrier; instances 2.. are CONTROL carriers
    # (observational, never claim obligations).
    if i > 0:
      record.carrierRole = crControl
    census.records.add(record)
    records.add(record)
    entries.add(carrierRes.get)
  # Instance order is the wave order: document instance 1 is the DEFECT
  # member (WAVE-FACING — the pipeline attributes results to the node's
  # bare function name, so RuntimeAxiomEntry.name is the EXAMINED symbol);
  # instances 2.. are CONTROL carriers riding under their own names.
  var eligibleCount = 0
  for i in 0 ..< records.len:
    if not records[i].censusEligible:
      continue
    inc eligibleCount
    if i == 0:
      var waveEntry = entries[i].entry
      waveEntry.name = examinedFn
      census.eligible.add(ExternalIrEntry(entry: waveEntry,
        funcDef: entries[i].funcDef, parseBound: entries[i].parseBound))
    else:
      var controlEntry = entries[i]
      controlEntry.carrierRole = "crControl"
      controlEntry.controlOf = modulePath & "::" & examinedFn
      census.eligible.add(controlEntry)
  logInfo("axiom_engine", "json-rpc errclass carriers synthesized (hash-bound " &
    "adoption " & domain.adoption.adoptedSpecHash[0 ..< 12] & "…): " &
    $domain.instances.len & " carriers (" & carrierNames[0] & " + " &
    $(domain.instances.len - 1) & " controls) over " & domain.symbol &
    " obligations=" & $records[0].generatedObligationCount &
    "/" & $records[records.len - 1].generatedObligationCount &
    " eligible=" & $eligibleCount & "/" & $records.len &
    " source=" & modulePath)
  for i in 0 ..< records.len:
    if not records[i].censusEligible:
      logInfo("axiom_engine", "json-rpc errclass carrier excluded: " &
        carrierNames[i] &
        " eligibility=" & $records[i].eligibility &
        " rejection=" & rejectionToken(records[i].rejection) &
        " source=" & modulePath)
  ok(records.len > 0 and records[0].censusEligible)

proc synthesizeTomlD2AgentCandidate*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: TomlD2AgentOverlayDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4 for the d2-agent overlay
  ## (docs/spec/toml_d2_agent_binding_contract.md): TWO constructed-IR
  ## carriers over one byte variable. The defect carrier's body is the code's
  ## actual four-member gate; the control carrier's body is forbid exactly —
  ## the differential design (defect SAT, control UNSAT) proves the gap is a
  ## set-membership defect, not a blanket gate failure. The obligation stays
  ## OPEN over the byte variable (preconditions are the domain conjuncts), so
  ## the SAT model binds c and the exact-input gate, the P4 pre-revalidation,
  ## and the original-code replay can fire.
  ##
  ## ok(true)  → defect carrier recorded and census-eligible (the gate may
  ##             pass; the control carrier rides under its own name);
  ## ok(false) → both carriers recorded and excluded (honest census outcome);
  ## err       → no carriers could be produced, so the examined symbol falls
  ##             back to its own census record.
  # One carrier pair per subject module per run: when the gate hits a governed
  # symbol twice (no --target), the second hit must not duplicate them.
  for existing in census.records:
    if existing.modulePath == modulePath and
        (existing.functionName == D2AgentDefectCarrierName or
         existing.functionName == D2AgentControlCarrierName):
      logInfo("axiom_engine",
        "toml d2-agent carriers already recorded — dedupe skip: " &
        examinedFn & " in " & modulePath)
      return ok(false)
  # The subject module bytes ride on the entries (§2.1a binding inputs); the
  # carriers themselves are constructed IR and never materialize subject
  # symbols.
  let moduleBytesOpt = resolver(modulePath)
  if moduleBytesOpt.isNone or moduleBytesOpt.get.len == 0:
    return err("overlay subject module bytes unavailable: " & modulePath)
  let moduleBytes = moduleBytesOpt.get
  let cVar = irVar(domain.domainVar, irTypeBitVec64())
  let forbidIr = d2ForbidPredicate(cVar, domain)

  proc makeCarrier(carrierName, groundingSymbol, groundingLines: string;
      body: IRExpr): Result[ExternalIrEntry, string] {.raises: [].} =
    ## One carrier: constructed-IR body, domain preconditions, the forbid
    ## claim β-spliced to the `result` slot exactly once. The provenance
    ## stamp is honest by construction: the carriers are ADOPTED MODELS, not
    ## extractions — the parse-bound components carry the grounding symbol's
    ## real EA measurement (which reports EA_UNSUPPORTED on the generic gate
    ## procs — legs stay empty, the canonical seal declines and the BMC lane
    ## decides the model), plus the deterministic derivation digest, plus the
    ## replay harness template that observes the ORIGINAL decoder.
    var composite = IRFuncDef(
      name: carrierName,
      params: @[IRFuncParam(name: domain.domainVar, ty: irTypeBitVec64())],
      retType: irTypeBool(),
      body: body)
    composite.preConditions = d2DomainPreconditions(cVar, domain)
    # THE ADOPTED CLAIM (docs/spec/toml_d2_agent_binding_contract.md):
    #   D(c) -> reject(c) = forbid(c)
    # The result slot receives a β-spliced clone of the carrier body —
    # exactly one splice, fail-closed — so the proposition's free variables
    # are exactly the byte parameter (the C_out composite's result-splice
    # pattern). For the control carrier the spliced claim is
    # forbid(c) == forbid(c): the UNSAT guard against spec injection.
    var rSplices = 0
    let claim = substituteParamUse(
      irEq(irVar("result", composite.retType), forbidIr),
      "result", body, rSplices)
    if rSplices != 1:
      return err("β-splice: the claim's result slot did not splice exactly " &
        "once (" & $rSplices & ")")
    # Fail-closed free-variable guard: the spliced proposition must reference
    # nothing beyond the byte parameter.
    var claimFree = initHashSet[string]()
    claimFree.incl(domain.domainVar)
    let unbound = collectFreeNames(claim, claimFree)
    if unbound.len > 0:
      return err("claim references unbound name(s): " & unbound.join(", "))
    composite.postConditions = @[claim]
    # Constructed-IR completeness bits: nothing was translated — the carrier
    # is built directly in IR, so every region it carries is fully spelled by
    # construction. The renderers and the solver re-decide downstream,
    # fail-closed, exactly as for the predecessor overlays' spliced claims.
    composite.translationLossFree = true
    composite.bindingUniverseComplete = true
    composite.propositionRegionLossFree = true
    composite.lossOutsideBindingRegions = false
    # WP4-j.4 pattern: the completeness evidence artifact is keyed by the same
    # digest scheme the runner cache hashes (serializeIRFuncDef of the
    # delivered funcDef), so the pipeline's evidence lookup finds this carrier
    # the same way it finds materialized singles.
    let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
    let completenessEvidence = CompletenessEvidence(
      translationLossFree: composite.translationLossFree,
      bindingUniverseComplete: composite.bindingUniverseComplete,
      opaqueExpansionStatus: "none",
      sourceBindingCount: composite.params.len,
      irBindingCount: collectLetNames(composite.body).len + composite.params.len)
    saveEvidenceArtifact(irDigest, completenessEvidence)
    # Phase 1A dual-write: authenticated strict sibling at the same anchor
    # (fail-closed — an unmeasured capture keeps the legacy-only generation).
    discard saveCompletenessEvidenceDual(irDigest, composite,
      measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
        moduleBytes), completenessEvidence)
    let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
      functionName: carrierName)
    let entry = synthesizeExternalEntry(symRef, composite, moduleBytes)
    # §2.1a carrier binding (single origin, honest legs): the carrier name
    # never appears in the subject source, so name correspondence cannot
    # apply; the derivation digest folds the rule identity and the grounding
    # file:lines. The EA legs record the grounding symbol's REAL differential
    # outcome — EA_UNSUPPORTED on the stream-coupled generic gate procs — so
    # the binding never attests an extraction that did not happen.
    let derivationRule = "d2-gate-model-v1|rule=" & domain.ruleId &
      "|grounding=" & modulePath & ":" & groundingLines
    var parseBound = measureClaimCarrierParseBoundComponents(
      moduleBytes, groundingSymbol, derivationRule)
    # The replay binding (contract §replay): the stamped harness observes the
    # ORIGINAL decoder through its public API — the model byte c renders into
    # the <lit> slot at replay time; the <module> slot is fixed by the
    # overlay pin here. The body is the CLOSED template registry's (VS-2
    # §1.5, `d2AgentReplayHarnessBody`), resolved below exactly as the
    # retired engine const was consumed here.
    parseBound.replayHarnessTemplate =
      d2AgentReplayHarnessBody().replace(ReplayModulePlaceholder,
        domain.importModule)
    ok(ExternalIrEntry(entry: entry, funcDef: composite, parseBound: parseBound))

  let defectRes = makeCarrier(D2AgentDefectCarrierName,
    domain.defectGroundingSymbol, domain.defectGroundingLines,
    d2GatePredicate(cVar, domain.defectGates))
  if defectRes.isErr:
    return err(defectRes.error)
  let controlRes = makeCarrier(D2AgentControlCarrierName,
    domain.controlGroundingSymbol, domain.controlGroundingLines,
    cloneIRExpr(forbidIr))
  if controlRes.isErr:
    return err(controlRes.error)
  let defect = defectRes.get
  let control = controlRes.get
  let defectRecord = classifyCandidateForCensus(defect.entry, defect.funcDef)
  census.records.add(defectRecord)
  var controlRecord = classifyCandidateForCensus(control.entry, control.funcDef)
  controlRecord.carrierRole = crControl
  census.records.add(controlRecord)
  if defectRecord.censusEligible:
    # The eligible DEFECT entry is WAVE-FACING: the pipeline attributes
    # results to the node's bare function name, so RuntimeAxiomEntry.name is
    # the EXAMINED symbol — the disproof attributes to the frontier node whose
    # eligibility this synthesis decided. The claim identity stays the carrier
    # name everywhere else (census record, funcDef name, obligation ids). The
    # CONTROL carrier rides under its own name: its UNSAT is the differential's
    # spec-injection guard, verified through the same eligibility gate.
    var waveEntry = defect.entry
    waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry,
      funcDef: defect.funcDef, parseBound: defect.parseBound))
  if controlRecord.censusEligible:
    census.eligible.add(ExternalIrEntry(entry: control.entry,
      funcDef: control.funcDef, parseBound: control.parseBound,
      carrierRole: "crControl", controlOf: modulePath & "::" & examinedFn))
  logInfo("axiom_engine", "toml d2-agent overlay carriers synthesized: " &
    D2AgentDefectCarrierName & " (gate " & defect.funcDef.name & "=" &
    $domain.defectGates & ") + " & D2AgentControlCarrierName &
    " (forbid " & $domain.forbidLow & "/" & $domain.forbidMidLo & "/" &
    $domain.forbidMidHi & "/" & $domain.forbidEq & ")" &
    " domain=" & $domain.domainLower & "<=" & domain.domainVar &
    "<=" & $domain.domainBound &
    " exclusions=" & $domain.exclusions.len &
    " obligations=" & $defectRecord.generatedObligationCount &
    "/" & $controlRecord.generatedObligationCount &
    " eligible=" & $defectRecord.censusEligible & "/" &
    $controlRecord.censusEligible &
    " source=" & modulePath)
  if not defectRecord.censusEligible:
    logInfo("axiom_engine", "toml d2-agent defect carrier excluded: " &
      " eligibility=" & $defectRecord.eligibility &
      " rejection=" & rejectionToken(defectRecord.rejection) &
      " source=" & modulePath)
  if not controlRecord.censusEligible:
    logInfo("axiom_engine", "toml d2-agent control carrier excluded: " &
      " eligibility=" & $controlRecord.eligibility &
      " rejection=" & rejectionToken(controlRecord.rejection) &
      " source=" & modulePath)
  ok(defectRecord.censusEligible)

proc synthesizeNimLibp2pBytesviewSliceCandidate*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: NimLibp2pBytesviewSliceDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4 for the bytesview slice overlay
  ## (docs/spec/nim_libp2p_bytesview_slice_contract.md): TWO constructed-IR
  ## carriers over ONE length variable. The defect carrier's body is the
  ## template's ACTUAL length with the start offset pinned at 1 (e - 1) and
  ## its law side is the adopted inclusive law (e); the control carrier's
  ## body is the same template at b = 0 (e + 1) with the law side (e + 1) —
  ## the differential design (defect SAT, control UNSAT) proves the gap is a
  ## slice-length defect, not a blanket law failure. The obligation stays
  ## OPEN over the length variable (preconditions are the domain conjuncts),
  ## so the SAT model binds e, the P4 pre-revalidation, and the
  ## original-template replay can fire.
  ##
  ## ok(true)  → defect carrier recorded and census-eligible (the gate may
  ##             pass; the control carrier rides under its own name);
  ## ok(false) → both carriers recorded and excluded (honest census outcome);
  ## err       → no carriers could be produced, so the examined symbol falls
  ##             back to its own census record.
  # One carrier pair per subject module per run: when the gate hits a governed
  # symbol twice (no --target), the second hit must not duplicate them.
  for existing in census.records:
    if existing.modulePath == modulePath and
        (existing.functionName == BvSliceLenDefectCarrierName or
         existing.functionName == BvSliceLenControlCarrierName):
      logInfo("axiom_engine",
        "nim-libp2p bytesview slice carriers already recorded — dedupe skip: " &
        examinedFn & " in " & modulePath)
      return ok(false)
  # The subject module bytes ride on the entries (§2.1a binding inputs); the
  # carriers themselves are constructed IR and never materialize subject
  # symbols (the governed subject symbol is a TEMPLATE).
  let moduleBytesOpt = resolver(modulePath)
  if moduleBytesOpt.isNone or moduleBytesOpt.get.len == 0:
    return err("overlay subject module bytes unavailable: " & modulePath)
  let moduleBytes = moduleBytesOpt.get
  let eVar = irVar(domain.domainVar, irTypeBitVec64())
  # The closed-template-registry body (VS-2 §1.5 — fail-closed on an unknown
  # id; the lane's id is engine-owned, so an err here is an engine defect,
  # never spec text), resolved once for both carriers.
  let harnessTemplate = replayTemplate(BvSliceLenReplayTemplateId)
  if harnessTemplate.isErr:
    return err(harnessTemplate.error)

  proc makeCarrier(carrierName, groundingSymbol, groundingLines: string;
      model, law: IRExpr): Result[ExternalIrEntry, string] {.raises: [].} =
    ## One carrier: constructed-IR model body, domain preconditions, the
    ## adopted law β-spliced to the `result` slot exactly once. The
    ## provenance stamp is honest by construction: the carriers are ADOPTED
    ## MODELS, not extractions — the parse-bound components carry the
    ## grounding symbol's real EA measurement (which reports
    ## EA_UNSUPPORTED on the subject's TEMPLATE — the legs stay empty, the
    ## canonical seal declines and the BMC lane decides the model), plus the
    ## deterministic derivation digest, plus the replay harness template that
    ## observes the ORIGINAL template.
    var composite = IRFuncDef(
      name: carrierName,
      params: @[IRFuncParam(name: domain.domainVar, ty: irTypeBitVec64())],
      retType: irTypeBitVec64(),
      body: model)
    composite.preConditions = @[irGe(eVar, irLit(domain.domainLower)),
                                irLe(eVar, irLit(domain.domainBound))]
    # THE ADOPTED CLAIM (docs/spec/nim_libp2p_bytesview_slice_contract.md):
    #   D(e) -> L_actual(b, e) == L_incl(b, e)
    # The result slot receives a β-spliced clone of the carrier model —
    # exactly one splice, fail-closed — so the proposition's free variables
    # are exactly the length parameter (the C_out composite's result-splice
    # pattern). For the control carrier the spliced claim is
    # (e + 1) == (e + 1): the UNSAT guard against spec injection.
    var rSplices = 0
    let claim = substituteParamUse(
      irEq(irVar("result", composite.retType), law),
      "result", model, rSplices)
    if rSplices != 1:
      return err("β-splice: the claim's result slot did not splice exactly " &
        "once (" & $rSplices & ")")
    # Fail-closed free-variable guard: the spliced proposition must reference
    # nothing beyond the length parameter.
    var claimFree = initHashSet[string]()
    claimFree.incl(domain.domainVar)
    let unbound = collectFreeNames(claim, claimFree)
    if unbound.len > 0:
      return err("claim references unbound name(s): " & unbound.join(", "))
    composite.postConditions = @[claim]
    # Constructed-IR completeness bits: nothing was translated — the carrier
    # is built directly in IR, so every region it carries is fully spelled by
    # construction. The renderers and the solver re-decide downstream,
    # fail-closed, exactly as for the predecessor overlays' spliced claims.
    composite.translationLossFree = true
    composite.bindingUniverseComplete = true
    composite.propositionRegionLossFree = true
    composite.lossOutsideBindingRegions = false
    # WP4-j.4 pattern: the completeness evidence artifact is keyed by the same
    # digest scheme the runner cache hashes (serializeIRFuncDef of the
    # delivered funcDef), so the pipeline's evidence lookup finds this carrier
    # the same way it finds materialized singles.
    let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
    let completenessEvidence = CompletenessEvidence(
      translationLossFree: composite.translationLossFree,
      bindingUniverseComplete: composite.bindingUniverseComplete,
      opaqueExpansionStatus: "none",
      sourceBindingCount: composite.params.len,
      irBindingCount: collectLetNames(composite.body).len + composite.params.len)
    saveEvidenceArtifact(irDigest, completenessEvidence)
    # Phase 1A dual-write: authenticated strict sibling at the same anchor
    # (fail-closed — an unmeasured capture keeps the legacy-only generation).
    discard saveCompletenessEvidenceDual(irDigest, composite,
      measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
        moduleBytes), completenessEvidence)
    let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
      functionName: carrierName)
    let entry = synthesizeExternalEntry(symRef, composite, moduleBytes)
    # §2.1a carrier binding (single origin, honest legs): the carrier name
    # never appears in the subject source, so name correspondence cannot
    # apply; the derivation digest folds the rule identity and the grounding
    # file:lines. The EA legs record the grounding symbol's REAL differential
    # outcome — EA_UNSUPPORTED on the subject's template — so the binding
    # never attests an extraction that did not happen.
    let derivationRule = "bv-slice-length-model-v1|rule=" & domain.ruleId &
      "|grounding=" & modulePath & ":" & groundingLines
    var parseBound = measureClaimCarrierParseBoundComponents(
      moduleBytes, groundingSymbol, derivationRule)
    # The replay binding (contract §4): the stamped harness observes the
    # ORIGINAL template through its defining module — the model value e
    # renders into the <lit> slot at replay time; the <module> slot is fixed
    # by the overlay pin here. The body comes from the CLOSED template
    # registry (VS-2 §1.5), resolved once per synthesis below.
    parseBound.replayHarnessTemplate =
      harnessTemplate.get.replace(ReplayModulePlaceholder, domain.importModule)
    ok(ExternalIrEntry(entry: entry, funcDef: composite, parseBound: parseBound))

  let defectRes = makeCarrier(BvSliceLenDefectCarrierName,
    domain.defectGroundingSymbol, domain.defectGroundingLines,
    domain.defectModel, domain.defectLaw)
  if defectRes.isErr:
    return err(defectRes.error)
  let controlRes = makeCarrier(BvSliceLenControlCarrierName,
    domain.controlGroundingSymbol, domain.controlGroundingLines,
    domain.controlModel, domain.controlLaw)
  if controlRes.isErr:
    return err(controlRes.error)
  let defect = defectRes.get
  let control = controlRes.get
  let defectRecord = classifyCandidateForCensus(defect.entry, defect.funcDef)
  census.records.add(defectRecord)
  var controlRecord = classifyCandidateForCensus(control.entry, control.funcDef)
  controlRecord.carrierRole = crControl
  census.records.add(controlRecord)
  if defectRecord.censusEligible:
    # The eligible DEFECT entry is WAVE-FACING: the pipeline attributes
    # results to the node's bare function name, so RuntimeAxiomEntry.name is
    # the EXAMINED symbol — the disproof attributes to the frontier node whose
    # eligibility this synthesis decided. The claim identity stays the carrier
    # name everywhere else (census record, funcDef name, obligation ids). The
    # CONTROL carrier rides under its own name: its UNSAT is the differential's
    # spec-injection guard, verified through the same eligibility gate.
    var waveEntry = defect.entry
    waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry,
      funcDef: defect.funcDef, parseBound: defect.parseBound))
  if controlRecord.censusEligible:
    census.eligible.add(ExternalIrEntry(entry: control.entry,
      funcDef: control.funcDef, parseBound: control.parseBound,
      carrierRole: "crControl", controlOf: modulePath & "::" & examinedFn))
  logInfo("axiom_engine", "nim-libp2p bytesview slice carriers synthesized: " &
    BvSliceLenDefectCarrierName & " (model " & $domain.defectModel & ") + " &
    BvSliceLenControlCarrierName & " (model " & $domain.controlModel & ")" &
    " domain=" & $domain.domainLower & "<=" & domain.domainVar &
    "<=" & $domain.domainBound &
    " obligations=" & $defectRecord.generatedObligationCount &
    "/" & $controlRecord.generatedObligationCount &
    " eligible=" & $defectRecord.censusEligible & "/" &
    $controlRecord.censusEligible &
    " source=" & modulePath)
  if not defectRecord.censusEligible:
    logInfo("axiom_engine", "nim-libp2p bytesview slice defect carrier excluded: " &
      " eligibility=" & $defectRecord.eligibility &
      " rejection=" & rejectionToken(defectRecord.rejection) &
      " source=" & modulePath)
  if not controlRecord.censusEligible:
    logInfo("axiom_engine", "nim-libp2p bytesview slice control carrier excluded: " &
      " eligibility=" & $controlRecord.eligibility &
      " rejection=" & rejectionToken(controlRecord.rejection) &
      " source=" & modulePath)
  ok(defectRecord.censusEligible)


func overlayDeclaresLibp2pTicketWaitSubject*(domain: NimLibp2pTicketWaitDomain;
    fnName, modulePath: string): bool {.raises: [].} =
  ## D4 membership for the ticket-wait overlay: the hit is a subject symbol
  ## the overlay governs -- including the two constructed carrier names. The
  ## module-path gate keeps the binding inert for every other subject tree.
  modulePath == domain.modulePath and
    (fnName in domain.symbols or fnName == TicketWaitDefectCarrierName or
     fnName == TicketWaitControlCarrierName)

func libp2pTicketWaitCarrierTargetRouting*(target: string;
    domain: NimLibp2pTicketWaitDomain): tuple[
    routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## Target routing for the ticket-wait carriers: a canonical ``module::fn``
  ## target naming an overlay-governed symbol (carriers included) routes to
  ## the carrier synthesizer; a BARE carrier name routes to the overlay's own
  ## module. Non-governed hits never route (routed=false).
  let bareCarriers = [TicketWaitDefectCarrierName,
                      TicketWaitControlCarrierName]
  let colonPos = target.find("::")
  if colonPos <= 0:
    for carrier in bareCarriers:
      if target == carrier:
        return (true, target, domain.modulePath)
    return (false, "", "")
  if colonPos + 2 > target.len - 1:
    return (false, "", "")
  let targetModule = target[0 ..< colonPos]
  let targetFn = target[colonPos + 2 .. ^1]
  let declared = overlayDeclaresLibp2pTicketWaitSubject(domain, targetFn,
    targetModule)
  if declared:
    (true, targetFn, targetModule)
  else:
    (false, "", "")

proc verifyLibp2pTicketWaitSubjectPin*(domain: NimLibp2pTicketWaitDomain;
    subjectRoot: string): Result[bool, string] {.raises: [], axiomDecision,
    axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The REAL subject-pin check: the governed module's bytes under the run's
  ## subject root must hash to subject.blobSha256. A root without the
  ## governed module is INERT here (ok(false)).
  verifySubjectBlobPin("ticket wait", domain.modulePath,
    domain.subjectBlobSha256, subjectRoot)


proc synthesizeNimLibp2pTicketWaitCandidate*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: NimLibp2pTicketWaitDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""):
    Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4 for the ticket-wait overlay: TWO constructed-IR carriers over
  ## ONE wait variable w. The defect carrier's body is the truncation model
  ## (w - 4294967296 over the wrap window) with the adopted law side (w); the
  ## control carrier's body is the law restated (w) with the law side (w) --
  ## the differential design (defect SAT, control UNSAT). The obligation stays
  ## OPEN over w (preconditions are the domain conjuncts), so the SAT model
  ## binds w and the original-toBytes replay can fire.
  for existing in census.records:
    if existing.modulePath == modulePath and
        (existing.functionName == TicketWaitDefectCarrierName or
         existing.functionName == TicketWaitControlCarrierName):
      logInfo("axiom_engine",
        "nim-libp2p ticket wait carriers already recorded -- dedupe skip: " &
        examinedFn & " in " & modulePath)
      return ok(false)
  let moduleBytesOpt = resolver(modulePath)
  if moduleBytesOpt.isNone or moduleBytesOpt.get.len == 0:
    return err("overlay subject module bytes unavailable: " & modulePath)
  let moduleBytes = moduleBytesOpt.get
  let wVar = irVar(domain.domainVar, irTypeBitVec64())
  let harnessTemplate = replayTemplate(TicketWaitReplayTemplateId)
  if harnessTemplate.isErr:
    return err(harnessTemplate.error)

  proc makeCarrier(carrierName, groundingSymbol, groundingLines: string;
      model, law: IRExpr): Result[ExternalIrEntry, string] {.raises: [].} =
    var composite = IRFuncDef(
      name: carrierName,
      params: @[IRFuncParam(name: domain.domainVar, ty: irTypeBitVec64())],
      retType: irTypeBitVec64(),
      body: model)
    composite.preConditions = @[irGe(wVar, irLit(domain.domainLower)),
                                irLe(wVar, irLit(domain.domainBound))]
    # THE ADOPTED CLAIM (docs/spec/nim_libp2p_ticket_wait_truncation_contract.md):
    #   D(w) -> ticketWaitSigning(w) == ticketWaitAppliedTo(w)
    var rSplices = 0
    let claim = substituteParamUse(
      irEq(irVar("result", composite.retType), law),
      "result", model, rSplices)
    if rSplices != 1:
      return err("beta-splice: the claim's result slot did not splice exactly " &
        "once (" & $rSplices & ")")
    var claimFree = initHashSet[string]()
    claimFree.incl(domain.domainVar)
    let unbound = collectFreeNames(claim, claimFree)
    if unbound.len > 0:
      return err("claim references unbound name(s): " & unbound.join(", "))
    composite.postConditions = @[claim]
    composite.translationLossFree = true
    composite.bindingUniverseComplete = true
    composite.propositionRegionLossFree = true
    composite.lossOutsideBindingRegions = false
    let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
    let completenessEvidence = CompletenessEvidence(
      translationLossFree: composite.translationLossFree,
      bindingUniverseComplete: composite.bindingUniverseComplete,
      opaqueExpansionStatus: "none",
      sourceBindingCount: composite.params.len,
      irBindingCount: collectLetNames(composite.body).len + composite.params.len)
    saveEvidenceArtifact(irDigest, completenessEvidence)
    discard saveCompletenessEvidenceDual(irDigest, composite,
      measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
        moduleBytes), completenessEvidence)
    let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
      functionName: carrierName)
    let entry = synthesizeExternalEntry(symRef, composite, moduleBytes)
    let derivationRule = "ticket-wait-signing-model-v1|rule=" & domain.ruleId &
      "|grounding=" & modulePath & ":" & groundingLines
    var parseBound = measureClaimCarrierParseBoundComponents(
      moduleBytes, groundingSymbol, derivationRule)
    parseBound.replayHarnessTemplate =
      harnessTemplate.get.replace(ReplayModulePlaceholder, domain.importModule)
    ok(ExternalIrEntry(entry: entry, funcDef: composite, parseBound: parseBound))

  let defectRes = makeCarrier(TicketWaitDefectCarrierName,
    domain.defectGroundingSymbol, domain.defectGroundingLines,
    domain.defectModel, domain.defectLaw)
  if defectRes.isErr:
    return err(defectRes.error)
  let controlRes = makeCarrier(TicketWaitControlCarrierName,
    domain.controlGroundingSymbol, domain.controlGroundingLines,
    domain.controlModel, domain.controlLaw)
  if controlRes.isErr:
    return err(controlRes.error)
  let defect = defectRes.get
  let control = controlRes.get
  let defectRecord = classifyCandidateForCensus(defect.entry, defect.funcDef)
  census.records.add(defectRecord)
  var controlRecord = classifyCandidateForCensus(control.entry, control.funcDef)
  controlRecord.carrierRole = crControl
  census.records.add(controlRecord)
  if defectRecord.censusEligible:
    var waveEntry = defect.entry
    waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry,
      funcDef: defect.funcDef, parseBound: defect.parseBound))
  if controlRecord.censusEligible:
    census.eligible.add(ExternalIrEntry(entry: control.entry,
      funcDef: control.funcDef, parseBound: control.parseBound,
      carrierRole: "crControl", controlOf: modulePath & "::" & examinedFn))
  logInfo("axiom_engine", "nim-libp2p ticket wait carriers synthesized: " &
    TicketWaitDefectCarrierName & " (model " & $domain.defectModel & ") + " &
    TicketWaitControlCarrierName & " (model " & $domain.controlModel & ")" &
    " domain=" & $domain.domainLower & "<=" & $domain.domainVar &
    "<=" & $domain.domainBound &
    " obligations=" & $defectRecord.generatedObligationCount &
    "/" & $controlRecord.generatedObligationCount &
    " eligible=" & $defectRecord.censusEligible & "/" &
    $controlRecord.censusEligible &
    " source=" & modulePath)
  ok(defectRecord.censusEligible)

func retypeSidecarVar(e: IRExpr; targetName: string; paramTy: IRType): IRExpr {.raises: [].} =
  case e.kind
  of irLit: e
  of irVar:
    (if e.varName == targetName: irVar(e.varName, paramTy) else: e)
  of irBinOp:
    irBinOp(e.binOp, retypeSidecarVar(e.binLhs, targetName, paramTy), retypeSidecarVar(e.binRhs, targetName, paramTy))
  else: nil

func resolveSidecarValueParam(fd: IRFuncDef; domain: SidecarDomain):
    tuple[ok: bool; err: string; target: string; paramTy: IRType] {.raises: [].} =
  result.ok = true
  if fd.isRecursive:
    result.ok = false
    result.err = "sidecar scope: recursive subject body"
    return
  if fd.recordedBindings.len > 0:
    result.ok = false
    result.err = "sidecar scope: subject body carries let-bindings outside the " &
      "pure-expression scope of this sidecar"
    return
  let names = collectFreeNames(fd.body, initHashSet[string]())
  var referenced: seq[string]
  for name in names:
    for p in fd.params:
      if p.name == name and name notin referenced:
        referenced.add(name)
  if referenced.len != 1:
    result.ok = false
    result.err = "sidecar scope: subject body must reference exactly one value parameter"
    return
  result.target = referenced[0]
  if result.target != domain.valueParam:
    result.ok = false
    result.err = "sidecar binding: the subject's value parameter is '" &
      result.target & "' but the sidecar's propositions declare '" &
      domain.valueParam & "' — the adoption does not bind this signature"
    return
  result.paramTy = irTypeBitVec64()
  for p in fd.params:
    if p.name == result.target: result.paramTy = p.ty

proc synthesizeSidecarCarrier(fd: IRFuncDef; target: string; paramTy: IRType;
    prop: SidecarProposition; domain: SidecarDomain; modulePath,
    subjectRepoRoot, sourceContent: string):
    tuple[ok: bool; err: string; record: CandidateCensusRecord;
          irEntry: ExternalIrEntry] {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result.ok = true
  let carrierName = sidecarCarrierName(domain, prop.kind)
  let preIr = retypeSidecarVar(prop.pre, target, paramTy)
  let postIr = retypeSidecarVar(prop.post, target, paramTy)
  if preIr.isNil or postIr.isNil:
    result.ok = false
    result.err = "sidecar " & prop.kind & " proposition IR is outside the " &
      "closed grammar's node set (internal parse invariant broken)"
    return
  var composite = fd
  composite.name = carrierName
  composite.body = fd.body
  # Carrier params = the MODEL's variables: exactly the one value parameter
  # the body references. The original signature's remaining formals (the
  # typedesc discriminator) are not value parameters - the solver cannot
  # bind them, and the replay's exact-input gate requires every formal to
  # carry a model binding, so a formal that stayed would demote every
  # replay fail-closed (measured 2026-10-19: `model does not bind parameter
  # 'btype'`). The dropped formal is not lost: the ORIGINAL signature stays
  # pinned by the adoption's subject blob, and the typedesc formal renders
  # in the replay call as the MEASURED carrier token
  # (`decodedLength(Base36Types, <lit>)` - measureClaimCarrierParseBound
  # Components). The d2 carriers carry exactly their one model variable on
  # the same principle.
  composite.params = @[IRFuncParam(name: target, ty: paramTy)]
  composite.preConditions = @[preIr]
  # THE ADOPTED PROPOSITION (docs/spec/nim_stew_base36_sidecar_contract.md):
  # <pre> -> <post[result := body]>. The result slot receives a beta-spliced
  # clone of the ORIGINAL subject body - exactly one splice, fail-closed -
  # so the proposition's free variables are exactly the subject's value
  # parameter (the C_out composite's result-splice pattern).
  var rSplices = 0
  let claim = substituteParamUse(postIr, "result", fd.body, rSplices)
  if rSplices != 1:
    result.ok = false
    result.err = "β-splice: the " & prop.kind &
      " proposition's result slot did not splice exactly once (" &
      $rSplices & ")"
    return
  # Fail-closed free-variable guard: the spliced proposition must reference
  # nothing beyond the subject's value parameter.
  var claimFree = initHashSet[string]()
  claimFree.incl(target)
  let unbound = collectFreeNames(claim, claimFree)
  if unbound.len > 0:
    result.ok = false
    result.err = "sidecar " & prop.kind &
      " proposition references unbound name(s): " & unbound.join(", ")
    return
  composite.postConditions = @[claim]
  # The carried region IS the original body (materialized whole under the
  # pure-expression scope guard above); the proposition region is the
  # spliced body itself. The renderers and the solver re-decide the
  # completeness bits downstream, fail-closed - the carrier does not widen
  # the subject's own loss record (the C_out carrier's discipline).
  composite.translationLossFree = true
  composite.bindingUniverseComplete = fd.bindingUniverseComplete
  composite.propositionRegionLossFree = true
  composite.lossOutsideBindingRegions = fd.lossOutsideBindingRegions
  # WP4-j.4 pattern: the completeness evidence artifact is keyed by the
  # same digest scheme the runner cache hashes (serializeIRFuncDef of the
  # delivered funcDef), so the pipeline's evidence lookup finds this
  # carrier the same way it finds materialized singles.
  let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
  let completenessEvidence = CompletenessEvidence(
    translationLossFree: composite.translationLossFree,
    bindingUniverseComplete: composite.bindingUniverseComplete,
    opaqueExpansionStatus: "none",
    sourceBindingCount: composite.params.len,
    irBindingCount: collectLetNames(composite.body).len + composite.params.len)
  saveEvidenceArtifact(irDigest, completenessEvidence)
  # Phase 1A dual-write: authenticated strict sibling at the same anchor
  # (fail-closed - an unmeasured capture keeps the legacy-only generation).
  discard saveCompletenessEvidenceDual(irDigest, composite,
    measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
      sourceContent), completenessEvidence)
  let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
    functionName: carrierName)
  var entry = synthesizeExternalEntry(symRef, composite,
    sourceContent)
  # The sidecar DECLARES an obligation (pre AND post are present): the
  # no-obligation scope contract treats expectedObligation=true with zero
  # derived obligations as a scope mismatch (fail), never a silent no-op.
  entry.expectedObligation = true
  var record = classifyCandidateForCensus(entry, composite)
  # The sidecar proposition role is the carrier role: "control" is the
  # differential's observational injection guard, never a claim obligation.
  if prop.kind == "control":
    record.carrierRole = crControl
  # sec 2.1a single-origin claim-carrier measurement: ONE EA leg for the
  # overlay's original subject symbol plus the deterministic result-splice
  # derivation digest, plus the measured typedesc carrier token the S6
  # replay needs (`<symbol>(<carrier>, <valueLit>)`). The materializer's
  # own parseBound is measured FOR the subject symbol, which the seal
  # would reject under carrier-name correspondence - the carrier carries
  # its own single-origin measurement instead.
  let parseBound = measureClaimCarrierParseBoundComponents(
    sourceContent, domain.symbol,
    SidecarGrammarV1 & "|rule=" & domain.ruleId & "|kind=" & prop.kind)
  let irEntry = ExternalIrEntry(entry: entry, funcDef: composite,
    parseBound: parseBound)
  result.record = record
  result.irEntry = irEntry
  result.ok = true

proc synthesizeNimSidecarCandidates*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: SidecarDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4 for the proposition sidecar
  ## (docs/spec/nim_stew_base36_sidecar_contract.md): one carrier per adopted
  ## proposition (defect + control) over the governed subject symbol, in the
  ## C_out attach pattern — the subject body is materialized UNCHANGED and
  ## each carrier CARRIES it as its own body; the proposition's post has its
  ## `result` slot β-spliced onto that body exactly once. Unlike the d2
  ## lane's constructed carriers, the model here IS the original function
  ## body: the solver decides the subject's own arithmetic directly, and the
  ## replay observes the same body through the subject's real symbol
  ## (`<symbol>(<carrier>, <valueLit>)` — the measured typedesc token).
  ##
  ## ok(true)  → the defect carrier is recorded and census-eligible;
  ## ok(false) → carriers recorded and excluded (honest census outcome);
  ## err       → no carriers could be produced, so the examined symbol falls
  ##             back to its own census record.
  # One carrier pair per subject symbol per run: a second gate hit (no
  # --target) must not duplicate either carrier.
  for kind in ["defect", "control"]:
    let carrierName = sidecarCarrierName(domain, kind)
    for existing in census.records:
      if existing.functionName == carrierName and
          existing.modulePath == modulePath:
        logInfo("axiom_engine",
          "sidecar carriers already recorded — dedupe skip: " &
          examinedFn & " in " & modulePath)
        return ok(false)
  let mat = materializeExternalIR(
    SubjectSymbolRef(relativeModulePath: modulePath, functionName: domain.symbol),
    resolver, subjectRepoRoot)
  if mat.outcome != moMaterialized:
    return err("sidecar symbol '" & domain.symbol & "' materialization: " &
      $mat.outcome)
  let fd = mat.entry.funcDef
  let targetRes = resolveSidecarValueParam(fd, domain)
  if not targetRes.ok:
    return err(targetRes.err)
  let target = targetRes.target
  let paramTy = targetRes.paramTy
  var defectRecord: CandidateCensusRecord
  var controlRecord: CandidateCensusRecord
  var defectIrEntry = ExternalIrEntry(entry: RuntimeAxiomEntry(),
    funcDef: IRFuncDef(), parseBound: SubjectParseBoundComponents())
  var controlIrEntry = defectIrEntry
  for prop in domain.propositions:
    let built = synthesizeSidecarCarrier(fd, target, paramTy, prop, domain,
      modulePath, subjectRepoRoot, mat.entry.entry.sourceContent)
    if not built.ok:
      return err(built.err)
    census.records.add(built.record)
    if prop.kind == "defect":
      defectRecord = built.record
      defectIrEntry = built.irEntry
    else:
      controlRecord = built.record
      controlIrEntry = built.irEntry
  if defectRecord.censusEligible:
    # The eligible DEFECT entry is WAVE-FACING: the pipeline attributes
    # results to the node's bare function name, so RuntimeAxiomEntry.name is
    # the EXAMINED symbol. The claim identity stays the carrier name
    # everywhere else (census record, funcDef name, obligation ids). The
    # CONTROL carrier rides under its own name: its UNSAT is the
    # differential's injection guard, verified through the same eligibility
    # gate.
    var waveEntry = defectIrEntry.entry
    waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry,
      funcDef: defectIrEntry.funcDef, parseBound: defectIrEntry.parseBound))
  if controlRecord.censusEligible:
    var stampedControl = controlIrEntry
    stampedControl.carrierRole = "crControl"
    stampedControl.controlOf = modulePath & "::" & examinedFn
    census.eligible.add(stampedControl)
  logInfo("axiom_engine", "sidecar carriers synthesized (hash-bound adoption " &
    domain.adoption.adoptedSpecHash[0 ..< 12] & "…): " &
    sidecarCarrierName(domain, "defect") & " [" & domain.propositions[0].preText &
    " -> " & domain.propositions[0].postText & "] + " &
    sidecarCarrierName(domain, "control") & " [" & domain.propositions[1].preText &
    " -> " & domain.propositions[1].postText & "]" &
    " obligations=" & $defectRecord.generatedObligationCount &
    "/" & $controlRecord.generatedObligationCount &
    " eligible=" & $defectRecord.censusEligible & "/" &
    $controlRecord.censusEligible &
    " source=" & modulePath)
  if not defectRecord.censusEligible:
    logInfo("axiom_engine", "sidecar defect carrier excluded: " &
      " eligibility=" & $defectRecord.eligibility &
      " rejection=" & rejectionToken(defectRecord.rejection) &
      " source=" & modulePath)
  if not controlRecord.censusEligible:
    logInfo("axiom_engine", "sidecar control carrier excluded: " &
      " eligibility=" & $controlRecord.eligibility &
      " rejection=" & rejectionToken(controlRecord.rejection) &
      " source=" & modulePath)
  ok(defectRecord.censusEligible)

proc synthesizeBase36RelationalCandidate*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: Base36OverlayDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4: one relational candidate per overlay subject —
  ## `<outer>(<inner>(n))` as a single IRFuncDef whose body is the
  ## β-composition of the two materialized bodies, whose preconditions are
  ## the overlay domain as real IRExpr, and whose census record replaces the
  ## single-symbol records (the claim is about the pair; each single symbol
  ## stays excluded by the constant-divisor rule on its own).
  ##
  ## ok(true)  → composite recorded and census-eligible (the gate may pass);
  ## ok(false) → composite recorded and excluded (honest census outcome);
  ## err       → no composite could be produced, so the caller falls back to
  ##             the examined symbol's own census path.
  ##
  ## Scope guards are fail-closed: let-bindings or recursion in a subject
  ## body are outside this overlay's pure-expression scope, and the census —
  ## not this proc — decides eligibility of whatever composite IS produced.
  # One composite per subject module per run: when both overlay symbols flow
  # through the gate (no --target), the second hit must not duplicate the
  # candidate — it is already recorded, so the node is excluded.
  for existing in census.records:
    if existing.functionName == Base36SizingCompositeName and
        existing.modulePath == modulePath:
      logInfo("axiom_engine",
        "base36 overlay composite already recorded — dedupe skip: " &
        examinedFn & " in " & modulePath)
      return ok(false)
  let outerMat = materializeExternalIR(
    SubjectSymbolRef(relativeModulePath: modulePath, functionName: domain.outerSymbol),
    resolver, subjectRepoRoot)
  if outerMat.outcome != moMaterialized:
    return err("overlay symbol '" & domain.outerSymbol & "' materialization: " &
      $outerMat.outcome)
  let innerMat = materializeExternalIR(
    SubjectSymbolRef(relativeModulePath: modulePath, functionName: domain.innerSymbol),
    resolver, subjectRepoRoot)
  if innerMat.outcome != moMaterialized:
    return err("overlay symbol '" & domain.innerSymbol & "' materialization: " &
      $innerMat.outcome)
  let outerFd = outerMat.entry.funcDef
  let innerFd = innerMat.entry.funcDef
  if outerFd.recordedBindings.len > 0 or innerFd.recordedBindings.len > 0:
    return err("overlay scope: subject bodies carry let-bindings outside the " &
      "pure-expression scope of this overlay")
  if outerFd.isRecursive or innerFd.isRecursive:
    return err("overlay scope: recursive subject body")
  # The value parameter is the one the body actually references; the typedesc
  # carrier never appears as an irVar. Exactly one such parameter is required.
  func referencedParam(fd: IRFuncDef): Option[string] =
    let names = collectFreeNames(fd.body, initHashSet[string]())
    var referenced: seq[string]
    for name in names:
      for p in fd.params:
        if p.name == name and name notin referenced:
          referenced.add(name)
    if referenced.len == 1: some(referenced[0]) else: none(string)
  let outerTarget = referencedParam(outerFd)
  let innerTarget = referencedParam(innerFd)
  if outerTarget.isNone or innerTarget.isNone:
    return err("overlay scope: each subject body must reference exactly one " &
      "value parameter (outer: " & $outerTarget.isSome & ", inner: " &
      $innerTarget.isSome & ")")
  var outerParamNames: HashSet[string]
  for p in outerFd.params: outerParamNames.incl(p.name)
  if innerTarget.get notin outerParamNames:
    return err("composite binding: inner value parameter '" & innerTarget.get &
      "' is not bound by the composite parameter list")
  var splices = 0
  let compositeBody = substituteParamUse(outerFd.body, outerTarget.get,
    innerFd.body, splices)
  if splices == 0:
    return err("β-substitution: outer body never references its value parameter")
  var compositeParams: HashSet[string]
  for p in outerFd.params: compositeParams.incl(p.name)
  let unbound = collectFreeNames(compositeBody, compositeParams)
  if unbound.len > 0:
    return err("composite body references unbound name(s): " & unbound.join(", "))
  var paramTy = irTypeBitVec64()
  for p in outerFd.params:
    if p.name == outerTarget.get: paramTy = p.ty
  var composite = outerFd
  composite.name = Base36SizingCompositeName
  composite.body = compositeBody
  composite.preConditions = @[
    irGe(irVar(outerTarget.get, paramTy), irLit(domain.domainLower)),
    irLe(irVar(outerTarget.get, paramTy), irLit(domain.domainBound))]
  # (d) The postcondition is stated result-free: the `result` slot receives a
  # β-spliced clone of the composite body (substituteParamUse), so the
  # proposition's free variables are exactly the value parameter — inside
  # the rule-S closure — and no unresolved `result` fact is minted. The
  # conjunctive form carries the roundtrip equality plus the two overflow
  # goals the kernel discharges from the domain hypotheses (mirroring the
  # SMT-side goal shape and Denotation.lean:384-416).
  var rSplices = 0
  let roundtripEq = substituteParamUse(
    irEq(irVar("result", composite.retType), irVar(outerTarget.get, paramTy)),
    "result", compositeBody, rSplices)
  var oSplices = 0
  let overflowDec = substituteParamUse(
    irLe(irBinOp(boMul, irVar("result", composite.retType), irLit(179)),
      irLit(9223372036854775807'i64)),
    "result", compositeBody, oSplices)
  let overflowEnc = irLe(
    irBinOp(boMul, irVar(outerTarget.get, paramTy), irLit(277)),
    irLit(9223372036854775807'i64))
  if rSplices != 1 or oSplices != 1:
    return err("β-splice: postcondition result slots did not splice exactly " &
      "once (roundtrip=" & $rSplices & ", overflow=" & $oSplices & ")")
  composite.postConditions = @[
    irAnd(irAnd(roundtripEq, overflowEnc), overflowDec)]
  # The composite claims exactly the conjunction of the two source
  # certifications: both bodies translated loss-free (the parenthesized
  # subexpressions included) and both binding universes inventory-verified.
  # Pure substitution introduces no guard and no statement form, so the
  # proposition region stays loss-free exactly when both sources are.
  composite.translationLossFree =
    outerFd.translationLossFree and innerFd.translationLossFree
  composite.bindingUniverseComplete =
    outerFd.bindingUniverseComplete and innerFd.bindingUniverseComplete
  composite.propositionRegionLossFree =
    outerFd.propositionRegionLossFree and innerFd.propositionRegionLossFree
  composite.lossOutsideBindingRegions =
    outerFd.lossOutsideBindingRegions or innerFd.lossOutsideBindingRegions
  # WP4-j.4: the completeness evidence artifact is keyed by the same digest
  # scheme the runner cache hashes (serializeIRFuncDef of the delivered
  # funcDef), so the pipeline's evidence lookup finds this composite the same
  # way it finds materialized singles.
  let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
  let completenessEvidence = CompletenessEvidence(
    translationLossFree: composite.translationLossFree,
    bindingUniverseComplete: composite.bindingUniverseComplete,
    opaqueExpansionStatus: "none",
    sourceBindingCount: composite.params.len,
    irBindingCount: collectLetNames(compositeBody).len + composite.params.len)
  saveEvidenceArtifact(irDigest, completenessEvidence)
  # Phase 1A dual-write: authenticated strict sibling at the same anchor
  # (fail-closed — an unmeasured capture keeps the legacy-only generation).
  discard saveCompletenessEvidenceDual(irDigest, composite,
    measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
      outerMat.entry.entry.sourceContent), completenessEvidence)
  let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
    functionName: Base36SizingCompositeName)
  let entry = synthesizeExternalEntry(symRef, composite,
    outerMat.entry.entry.sourceContent)
  # §2.1a-1: the extraction agreement is measured per ORIGINAL symbol against
  # the real subject bytes — the composite name never appears in the subject
  # source, so the single-symbol differential cannot apply to it. The carried
  # components hold BOTH originals' fail-closed EA legs plus the recorded
  # β-splice derivation digest; the canonical binding site enforces that both
  # legs agree before any seal (no EA-free composite seal exists).
  let compositeParseBound = measureCompositeParseBoundComponents(
    outerMat.entry.entry.sourceContent, domain.outerSymbol, domain.innerSymbol)
  let record = classifyCandidateForCensus(entry, composite)
  census.records.add(record)
  if record.censusEligible:
    # The eligible entry is WAVE-FACING: loop_driver stage2 attributes IR
    # pipeline results to nodes by the node's bare function name, so the
    # entry's RuntimeAxiomEntry.name must be the EXAMINED symbol whose
    # eligibility this composite decides. The claim identity stays the
    # composite everywhere else: census record name (dedupe + selection),
    # funcDef name (def/theorem/obligation ids), and the sealed
    # CanonicalLeanEvidence obligationId (both EA legs + β-splice derivation
    # + composite IR digest).
    var waveEntry = entry
    waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry, funcDef: composite,
      parseBound: compositeParseBound))
    logInfo("axiom_engine", "base36 overlay composite candidate accepted: " &
      Base36SizingCompositeName &
      " composition=" & domain.outerSymbol & "(" & domain.innerSymbol & "(" &
      domain.domainVar & "))" &
      " bound=" & $domain.domainBound &
      " obligations=" & $record.generatedObligationCount &
      " nonTrivial=" & $record.nonTrivialObligationCount &
      " source=" & modulePath)
    return ok(true)
  logInfo("axiom_engine", "base36 overlay composite candidate excluded: " &
    Base36SizingCompositeName &
    " eligibility=" & $record.eligibility &
    " rejection=" & rejectionToken(record.rejection) &
    " obligations=" & $record.generatedObligationCount &
    " nonTrivial=" & $record.nonTrivialObligationCount &
    " source=" & modulePath)
  ok(false)

func findRemModTerm(e: IRExpr; param: string; divisor: int64): IRExpr {.raises: [].} =
  ## First `<target> mod <divisor>` term in a deterministic pre-order walk;
  ## nil when the body carries none.
  if e == nil: return nil
  if e.kind == irBinOp and e.binOp == boRem and
      e.binLhs != nil and e.binLhs.kind == irVar and
      e.binLhs.varName == param and
      e.binRhs != nil and e.binRhs.kind == irLit and
      e.binRhs.litVal == divisor:
    return e
  case e.kind
  of irLet:
    result = findRemModTerm(e.letVal, param, divisor)
    if result == nil: result = findRemModTerm(e.letBody, param, divisor)
  of irIf:
    result = findRemModTerm(e.ifCond, param, divisor)
    if result == nil: result = findRemModTerm(e.ifThen, param, divisor)
    if result == nil: result = findRemModTerm(e.ifElse, param, divisor)
  of irCase:
    result = findRemModTerm(e.caseScrutinee, param, divisor)
    if result == nil:
      for br in e.caseBranches:
        result = findRemModTerm(br.body, param, divisor)
        if result != nil: break
    if result == nil: result = findRemModTerm(e.caseDefault, param, divisor)
  of irCall:
    result = nil
    for a in e.callArgs:
      result = findRemModTerm(a, param, divisor)
      if result != nil: break
  of irBinOp:
    result = findRemModTerm(e.binLhs, param, divisor)
    if result == nil: result = findRemModTerm(e.binRhs, param, divisor)
  of irUnaryOp:
    result = findRemModTerm(e.unaryArg, param, divisor)
  of irRecCall:
    result = nil
    for a in e.recArgs:
      result = findRemModTerm(a, param, divisor)
      if result != nil: break
  of irLoop:
    result = nil
    for i in e.loopInits:
      result = findRemModTerm(i, param, divisor)
      if result != nil: break
    if result == nil: result = findRemModTerm(e.loopCond, param, divisor)
    if result == nil: result = findRemModTerm(e.loopStep, param, divisor)
    if result == nil: result = findRemModTerm(e.loopBody, param, divisor)
    if result == nil:
      for inv in e.loopInvariants:
        result = findRemModTerm(inv, param, divisor)
        if result != nil: break
    if result == nil: result = findRemModTerm(e.loopVariant, param, divisor)
  of irCast:
    result = findRemModTerm(e.castExpr, param, divisor)
  of irLit, irFloatLit, irStringLit, irVar:
    result = nil

proc synthesizeBase32RemRangeCandidate*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: Base32RemOverlayDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4 for the rem overlay: one remainder-range candidate over the
  ## subject symbol. The subject body is materialized UNCHANGED and the
  ## relational claim is bound onto the body's OWN `<param> mod <divisor>`
  ## term — the term comes from the subject source, never re-modeled by the
  ## overlay (the claim names what the subject computes).
  ##
  ## ok(true)  → candidate recorded and census-eligible (the gate may pass);
  ## ok(false) → candidate recorded and excluded (honest census outcome);
  ## err       → no candidate could be produced, so the examined symbol falls
  ##             back to its own census record.
  # One candidate per subject module per run: when the gate hits the governed
  # symbol twice (no --target), the second hit must not duplicate it.
  for existing in census.records:
    if existing.functionName == Base32RemCandidateName and
        existing.modulePath == modulePath:
      logInfo("axiom_engine",
        "base32 rem overlay candidate already recorded — dedupe skip: " &
        examinedFn & " in " & modulePath)
      return ok(false)
  let mat = materializeExternalIR(
    SubjectSymbolRef(relativeModulePath: modulePath, functionName: domain.symbol),
    resolver, subjectRepoRoot)
  if mat.outcome != moMaterialized:
    return err("overlay symbol '" & domain.symbol & "' materialization: " &
      $mat.outcome)
  let fd = mat.entry.funcDef
  if fd.isRecursive:
    return err("overlay scope: recursive subject body")
  # The value parameter the body actually references — the claim binds onto a
  # term over the subject's real parameter, never over an invented name.
  func referencedParam(f: IRFuncDef): Option[string] =
    let names = collectFreeNames(f.body, initHashSet[string]())
    var referenced: seq[string]
    for name in names:
      for p in f.params:
        if p.name == name and name notin referenced:
          referenced.add(name)
    if referenced.len == 1: some(referenced[0]) else: none(string)
  let target = referencedParam(fd)
  if target.isNone:
    return err("overlay scope: subject body must reference exactly one value parameter")
  var paramTy = irTypeBitVec64()
  for p in fd.params:
    if p.name == target.get: paramTy = p.ty
  # Locate the subject's own `<param> mod <divisor>` term in the materialized
  # body (first match, deterministic walk). Let-bindings do NOT disqualify the
  # subject here — unlike the β-splice overlay, no binding is moved or
  # rewritten; the matched term's free-variable set is checked directly.
  let remTerm = findRemModTerm(fd.body, target.get, domain.divisor)
  if remTerm == nil:
    return err("overlay claim binding: the subject body contains no " &
      "<param> mod " & $domain.divisor & " term to bind the range claim onto")
  # Fail-closed shadowing guard: the matched term must be a pure term over the
  # subject parameter alone — any other free name (or a shadowed reading of it)
  # would state the claim about a different meaning.
  let remFree = collectFreeNames(remTerm, initHashSet[string]())
  if remFree.len != 1 or remFree[0] != target.get:
    return err("overlay claim binding: the matched mod term is not a pure " &
      "term over the subject parameter (free names: " & remFree.join(", ") & ")")
  # THE RELATIONAL CLAIM (docs/spec/nim_stew_base32_rem_binding_contract.md):
  #   0 <= length  ->  0 <= length mod <d>  AND  length mod <d> <= <d-1>
  #   (decodedLength: d = 8, stew/base32.nim:80)
  # Each conjunct splices a fresh structural clone of the subject's own term,
  # so the proposition's free variables are exactly the subject parameter. On
  # this nonnegative-dividend domain Nim's truncated mod and Lean's emod
  # coincide (Int.tmod_eq_emod_of_nonneg) — the coincidence is part of the
  # verified proposition as the discharged hypothesis, never prose.
  let claim = irAnd(
    irGe(cloneIRExpr(remTerm), irLit(0)),
    irLe(cloneIRExpr(remTerm), irLit(domain.divisor - 1)))
  var composite = fd
  composite.name = Base32RemCandidateName
  # The claim CARRIER's body is the spliced subject term itself — the exact
  # `<param> mod <divisor>` term the claim quantifies over (same composite
  # pattern as the base36 sizing overlay, whose carrier body is the β-spliced
  # composition of subject terms). The subject's FULL body is deliberately NOT
  # carried: its materialization collapses the `when btype is ...` result
  # selection into a loss-marked placeholder (translationLossFree=false), and
  # the canonical Int renderer is fail-closed on let-bound bodies — a carrier
  # holding that body would never reach the kernel (it would fall through to
  # the BitVec pipeline instead). The claim is result-free: the theorem never
  # references the carrier body, so the carrier holds only the term the claim
  # is about. No re-modeling: the term is a structural clone of the one
  # matched in the materialized subject body above.
  composite.body = cloneIRExpr(remTerm)
  composite.preConditions = @[irGe(irVar(target.get, paramTy), irLit(0))]
  composite.postConditions = @[claim]
  composite.translationLossFree = true
  composite.bindingUniverseComplete = fd.bindingUniverseComplete
  # The claim's proposition region is the spliced mod term — its completeness
  # is NOT inherited from the subject's loss channel. That channel records loss
  # in the subject's when/if result-selection branches; the claim region is
  # reconstructed by this synthesis and its completeness is decided downstream,
  # fail-closed, by the renderers that must spell it (lowerIRExprToLean,
  # lowerPostconditionToLean) and by the solver/kernel that must decide it.
  # Carrying the subject's false loss bit here would silently demote a
  # claim whose own region is fully spelled to an ineligible census record —
  # the honest measure is the region the claim actually occupies.
  composite.propositionRegionLossFree = true
  composite.lossOutsideBindingRegions = fd.lossOutsideBindingRegions
  # WP4-j.4 pattern: the completeness evidence artifact is keyed by the same
  # digest scheme the runner cache hashes (serializeIRFuncDef of the delivered
  # funcDef), so the pipeline's evidence lookup finds this composite the same
  # way it finds materialized singles.
  let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
  let completenessEvidence = CompletenessEvidence(
    translationLossFree: composite.translationLossFree,
    bindingUniverseComplete: composite.bindingUniverseComplete,
    opaqueExpansionStatus: "none",
    sourceBindingCount: composite.params.len,
    irBindingCount: collectLetNames(composite.body).len + composite.params.len)
  saveEvidenceArtifact(irDigest, completenessEvidence)
  # Phase 1A dual-write: authenticated strict sibling at the same anchor
  # (fail-closed — an unmeasured capture keeps the legacy-only generation).
  discard saveCompletenessEvidenceDual(irDigest, composite,
    measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
      mat.entry.entry.sourceContent), completenessEvidence)
  let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
    functionName: Base32RemCandidateName)
  let entry = synthesizeExternalEntry(symRef, composite,
    mat.entry.entry.sourceContent)
  let record = classifyCandidateForCensus(entry, composite)
  census.records.add(record)
  if record.censusEligible:
    # The eligible entry is WAVE-FACING: the pipeline attributes results to the
    # node's bare function name, so RuntimeAxiomEntry.name is the EXAMINED
    # symbol. The claim identity stays the overlay candidate name everywhere
    # else: census record, funcDef name, obligation ids.
    #
    # §2.1a claim-carrier measurement (main thread, same site as the base36
    # composite's two-leg measurement): ONE EA leg for the overlay's original
    # subject symbol plus the deterministic term-splice derivation digest.
    # The materializer's own parseBound is measured FOR the subject symbol,
    # which the seal would reject under carrier-name correspondence — the
    # carrier carries its own single-origin measurement instead.
    let carrierParseBound = measureClaimCarrierParseBoundComponents(
      mat.entry.entry.sourceContent, domain.symbol,
      "term-splice-v1|rule=" & domain.ruleId)
    var waveEntry = entry
    waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry, funcDef: composite,
      parseBound: carrierParseBound))
    logInfo("axiom_engine", "base32 rem overlay candidate accepted: " &
      Base32RemCandidateName &
      " dividend=" & domain.dividendVar &
      " mod=" & $domain.divisor &
      " claim=0<=" & domain.dividendVar & " mod " & $domain.divisor &
      " and " & domain.dividendVar & " mod " & $domain.divisor &
      " <= " & $(domain.divisor - 1) &
      " obligations=" & $record.generatedObligationCount &
      " nonTrivial=" & $record.nonTrivialObligationCount &
      " source=" & modulePath)
    return ok(true)
  logInfo("axiom_engine", "base32 rem overlay candidate excluded: " &
    Base32RemCandidateName &
    " eligibility=" & $record.eligibility &
    " rejection=" & rejectionToken(record.rejection) &
    " obligations=" & $record.generatedObligationCount &
    " nonTrivial=" & $record.nonTrivialObligationCount &
    " source=" & modulePath)
  ok(false)

proc synthesizeBase36CoutCandidate*(examinedFn, modulePath: string;
    resolver: ModuleContentResolver; domain: Base36CoutOverlayDomain;
    census: ExternalCandidateCensus; subjectRepoRoot: string = ""): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## D2/D3/D4 for the C_out overlay (docs/spec/nim_stew_base36_cout_contract.md):
  ## one out-sizing candidate over the subject symbol. The subject body is
  ## materialized UNCHANGED and the carrier carries it as its own body; the
  ## claim binds the subject's result — β-spliced to a fresh clone of that
  ## body, exactly once — against the overlay's pinned K (an external
  ## observation pinned as a claim constant; contract §3). The obligation
  ## stays OPEN over the value parameter: preconditions are the literal
  ## domain pin (low <= L and L <= high), so the SAT model binds L and the
  ## exact-input gate and P4 pre-revalidation can fire (contract §2 — 닫힌
  ## 명제 금지).
  ##
  ## ok(true)  → candidate recorded and census-eligible (the gate may pass);
  ## ok(false) → candidate recorded and excluded (honest census outcome);
  ## err       → no candidate could be produced, so the examined symbol falls
  ##             back to its own census record.
  # One candidate per subject module per run: when the gate hits the governed
  # symbol twice (no --target), the second hit must not duplicate it.
  for existing in census.records:
    if existing.functionName == Base36CoutCandidateName and
        existing.modulePath == modulePath:
      logInfo("axiom_engine",
        "base36 C_out overlay candidate already recorded — dedupe skip: " &
        examinedFn & " in " & modulePath)
      return ok(false)
  let mat = materializeExternalIR(
    SubjectSymbolRef(relativeModulePath: modulePath, functionName: domain.symbol),
    resolver, subjectRepoRoot)
  if mat.outcome != moMaterialized:
    return err("overlay symbol '" & domain.symbol & "' materialization: " &
      $mat.outcome)
  let fd = mat.entry.funcDef
  if fd.isRecursive:
    return err("overlay scope: recursive subject body")
  if fd.recordedBindings.len > 0:
    return err("overlay scope: subject body carries let-bindings outside the " &
      "pure-expression scope of this overlay")
  # The value parameter the body actually references — the claim binds onto the
  # subject's real parameter, never over an invented name.
  func referencedParam(f: IRFuncDef): Option[string] {.raises: [].} =
    let names = collectFreeNames(f.body, initHashSet[string]())
    var referenced: seq[string]
    for name in names:
      for p in f.params:
        if p.name == name and name notin referenced:
          referenced.add(name)
    if referenced.len == 1: some(referenced[0]) else: none(string)
  let target = referencedParam(fd)
  if target.isNone:
    return err("overlay scope: subject body must reference exactly one value parameter")
  var paramTy = irTypeBitVec64()
  for p in fd.params:
    if p.name == target.get: paramTy = p.ty
  var composite = fd
  composite.name = Base36CoutCandidateName
  composite.body = fd.body
  # THE OUT-SIZING CLAIM (docs/spec/nim_stew_base36_cout_contract.md):
  #   <low> <= L  and  L <= <high>  ->  decodedLength(L) >= <K>
  #   (decodedLength: (L*179) div 277, stew/base36.nim:60; K = 2 is the
  #   externally observed output length of the decision vector input, pinned
  #   as a claim constant — the engine carries the overlay's K, never a
  #   re-derived or hardcoded one). The result slot receives a β-spliced clone
  #   of the subject body — exactly one splice, fail-closed — so the
  #   proposition's free variables are exactly the subject parameter (the
  #   base36 composite's result-splice pattern). The claim is stated over the
  #   body the subject actually computes; nothing is re-modeled.
  composite.preConditions = @[
    irGe(irVar(target.get, paramTy), irLit(domain.domainLower)),
    irLe(irVar(target.get, paramTy), irLit(domain.domainBound))]
  var rSplices = 0
  let claim = substituteParamUse(
    irGe(irVar("result", composite.retType), irLit(domain.claimConstant)),
    "result", fd.body, rSplices)
  if rSplices != 1:
    return err("β-splice: the claim's result slot did not splice exactly once (" &
      $rSplices & ")")
  # Fail-closed free-variable guard: the spliced proposition must reference
  # nothing beyond the subject parameter.
  var claimFree = initHashSet[string]()
  claimFree.incl(target.get)
  let unbound = collectFreeNames(claim, claimFree)
  if unbound.len > 0:
    return err("claim references unbound name(s): " & unbound.join(", "))
  composite.postConditions = @[claim]
  # The claim's region is the β-spliced subject body — a pure expression the
  # materializer carried whole (no let, no when). Its completeness is decided
  # downstream, fail-closed, by the renderers that must spell it and by the
  # solver/kernel that must decide it — the carrier does not widen the subject's
  # own loss record into a claim about a region it reconstructed.
  composite.translationLossFree = true
  composite.bindingUniverseComplete = fd.bindingUniverseComplete
  composite.propositionRegionLossFree = true
  composite.lossOutsideBindingRegions = fd.lossOutsideBindingRegions
  # WP4-j.4 pattern: the completeness evidence artifact is keyed by the same
  # digest scheme the runner cache hashes (serializeIRFuncDef of the delivered
  # funcDef), so the pipeline's evidence lookup finds this candidate the same
  # way it finds materialized singles.
  let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
  let completenessEvidence = CompletenessEvidence(
    translationLossFree: composite.translationLossFree,
    bindingUniverseComplete: composite.bindingUniverseComplete,
    opaqueExpansionStatus: "none",
    sourceBindingCount: composite.params.len,
    irBindingCount: collectLetNames(composite.body).len + composite.params.len)
  saveEvidenceArtifact(irDigest, completenessEvidence)
  # Phase 1A dual-write: authenticated strict sibling at the same anchor
  # (fail-closed — an unmeasured capture keeps the legacy-only generation).
  discard saveCompletenessEvidenceDual(irDigest, composite,
    measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
      mat.entry.entry.sourceContent), completenessEvidence)
  let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
    functionName: Base36CoutCandidateName)
  let entry = synthesizeExternalEntry(symRef, composite,
    mat.entry.entry.sourceContent)
  let record = classifyCandidateForCensus(entry, composite)
  census.records.add(record)
  if record.censusEligible:
    # The eligible entry is WAVE-FACING: the pipeline attributes results to the
    # node's bare function name, so RuntimeAxiomEntry.name is the EXAMINED
    # symbol. The claim identity stays the overlay candidate name everywhere
    # else: census record, funcDef name, obligation ids.
    #
    # §2.1a claim-carrier measurement (main thread, same site as the base32 rem
    # carrier's single-leg measurement): ONE EA leg for the overlay's original
    # subject symbol plus the deterministic result-splice derivation digest.
    # The materializer's own parseBound is measured FOR the subject symbol,
    # which the seal would reject under carrier-name correspondence — the
    # carrier carries its own single-origin measurement instead.
    let carrierParseBound = measureClaimCarrierParseBoundComponents(
      mat.entry.entry.sourceContent, domain.symbol,
      "result-splice-v1|rule=" & domain.ruleId)
    var waveEntry = entry
    waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry, funcDef: composite,
      parseBound: carrierParseBound))
    logInfo("axiom_engine", "base36 C_out overlay candidate accepted: " &
      Base36CoutCandidateName &
      " subject=" & domain.symbol &
      " domain=" & $domain.domainLower & "<=" & domain.domainVar &
      "<=" & $domain.domainBound &
      " claim=" & domain.symbol & "(" & domain.domainVar & ") >= " &
      $domain.claimConstant &
      " decisionInput=" & domain.decisionInput &
      " obligations=" & $record.generatedObligationCount &
      " nonTrivial=" & $record.nonTrivialObligationCount &
      " source=" & modulePath)
    return ok(true)
  logInfo("axiom_engine", "base36 C_out overlay candidate excluded: " &
    Base36CoutCandidateName &
    " eligibility=" & $record.eligibility &
    " rejection=" & rejectionToken(record.rejection) &
    " obligations=" & $record.generatedObligationCount &
    " nonTrivial=" & $record.nonTrivialObligationCount &
    " source=" & modulePath)
  ok(false)

proc classifyExternalCandidate(fnName, modulePath: string; resolver: ModuleContentResolver;
                              census: ExternalCandidateCensus;
                              subjectRepoRoot: string = ""): bool {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Registry-miss branch: materialize the symbol from subject source through the
  ## subject-scoped resolver (OWNS subjectRoot; resolves location, never CWD —
  ## WP4-a B-5b) and census-classify it. Records the outcome either way.
  let (outcome, entry) = materializeExternalIR(
    SubjectSymbolRef(relativeModulePath: modulePath, functionName: fnName), resolver, subjectRepoRoot)
  if outcome == moMaterialized:
    # Census classification = base eligibility + the constant-divisor rule.
    # A candidate excluded here never reaches `eligible`, so the census
    # terminal and the solver invocation count cannot disagree.
    let record = classifyCandidateForCensus(entry.entry, entry.funcDef)
    census.records.add(record)
    if record.censusEligible:
      census.eligible.add(entry)
      return true
    logInfo("axiom_engine", "external candidate excluded: " & fnName &
      " eligibility=" & $record.eligibility &
      " rejection=" & rejectionToken(record.rejection) &
      " obligations=" & $record.generatedObligationCount &
      " nonTrivial=" & $record.nonTrivialObligationCount &
      " source=" & modulePath)
    return false
  elif outcome == moNotFound:
    logInfo("axiom_engine", "external candidate not found: " & fnName & " in " & modulePath)
  elif outcome == moAmbiguousOverload:
    logInfo("axiom_engine", "external candidate ambiguous overload: " & fnName & " in " & modulePath)
  elif outcome == moParseFailure:
    logInfo("axiom_engine", "external candidate parse failure: " & fnName & " in " & modulePath)
  elif outcome == moUnsupportedDeclKind:
    # An existing symbol must never be reported as absent. When admission
    # supplied diagnostic IR, retain its census row without making it eligible;
    # declarations without a diagnostic IR keep the existing log-only outcome.
    if entry.funcDef.name.len > 0 and entry.entry.name.len > 0:
      census.records.add(classifyUnsupportedCandidateForCensus(
        entry.entry, entry.funcDef))
    logInfo("axiom_engine", "external candidate unsupported decl kind: " & fnName &
      " in " & modulePath & " reason=" & entry.unsupportedReason)
  false

type
  WaveRename* = enum
    wrSole        ## sizing/rem/cout: the single eligible entry rides the
                  ## examined symbol's name
    wrDefectOnly  ## the DEFECT member of a differential pair (d2/sidecar/bv):
                  ## it rides examinedFn; the CONTROL member is published
                  ## separately under its own carrier name (wrOwnName)
    wrOwnName     ## the CONTROL member rides its own carrier name — the
                  ## differential's injection guard must stay addressable
                  ## under the carrier name

proc publishExternalCandidate*(census: var ExternalCandidateCensus;
    candidateName, examinedFn, modulePath, subjectRepoRoot, sourceContent: string;
    composite: IRFuncDef; parseBound: SubjectParseBoundComponents;
    waveRename: WaveRename; declareObligation: bool = false): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The deduped tail of all six external-subject synthesizers, in the exact
  ## current order (VS-2 REGISTRY_SPEC §2.2):
  ##   1. irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
  ##   2. CompletenessEvidence (sourceBindingCount = params, irBindingCount =
  ##      collectLetNames(body) + params)
  ##   3. saveEvidenceArtifact(irDigest, ev)
  ##   4. discard saveCompletenessEvidenceDual(irDigest, composite,
  ##        measureCompletenessSourceCapture(subjectRepoRoot, modulePath,
  ##        sourceContent), ev)
  ##   5. record = classifyCandidateForCensus(entry, composite);
  ##      census.records.add(record)
  ##   6. wave-facing rename per `waveRename`; census.eligible.add(...)
  ##   7. accepted/excluded log line (the generic tail fields in the lanes'
  ##      field order; the lane-specific prefix stays adapter-owned at flip
  ##      time)
  ##   8. return ok(record.censusEligible)
  ##
  ## Dedupe is NOT here — it is adapter-owned: each lane's dedupe key and
  ## its ok(false)-on-duplicate semantics are capability-specific today and
  ## must not drift. PR-0 (VS-2 coexistence): this core exists and is
  ## exercised by the P0-1 fixture test; the six lanes are NOT rewired onto
  ## it until their flip PRs. `declareObligation` extends the spec
  ## signature for the sidecar payload's expectedObligation=true contract.
  let irDigest = computeDeterministicCasKey(serializeIRFuncDef(composite))
  let completenessEvidence = CompletenessEvidence(
    translationLossFree: composite.translationLossFree,
    bindingUniverseComplete: composite.bindingUniverseComplete,
    opaqueExpansionStatus: "none",
    sourceBindingCount: composite.params.len,
    irBindingCount: collectLetNames(composite.body).len + composite.params.len)
  saveEvidenceArtifact(irDigest, completenessEvidence)
  # Phase 1A dual-write: authenticated strict sibling at the same anchor
  # (fail-closed — an unmeasured capture keeps the legacy-only generation).
  discard saveCompletenessEvidenceDual(irDigest, composite,
    measureCompletenessSourceCapture(subjectRepoRoot, modulePath, sourceContent),
    completenessEvidence)
  let symRef = SubjectSymbolRef(relativeModulePath: modulePath,
    functionName: candidateName)
  var entry = synthesizeExternalEntry(symRef, composite, sourceContent)
  if declareObligation:
    # The sidecar DECLARES an obligation (pre AND post are present): the
    # no-obligation scope contract treats expectedObligation=true with zero
    # derived obligations as a scope mismatch (fail), never a silent no-op.
    entry.expectedObligation = true
  var record = classifyCandidateForCensus(entry, composite)
  # The CONTROL member of a differential pair (wrOwnName) is observational:
  # it is never a claim obligation (CarrierRole.crControl).
  if waveRename == wrOwnName:
    record.carrierRole = crControl
  census.records.add(record)
  if record.censusEligible:
    # The eligible entry is WAVE-FACING: the pipeline attributes results to
    # the node's bare function name, so RuntimeAxiomEntry.name is the
    # EXAMINED symbol — except the CONTROL member of a differential pair
    # (wrOwnName), which must stay addressable under its own carrier name.
    var waveEntry = entry
    if waveRename != wrOwnName:
      waveEntry.name = examinedFn
    census.eligible.add(ExternalIrEntry(entry: waveEntry, funcDef: composite,
      parseBound: parseBound,
      carrierRole: (if waveRename == wrOwnName: "crControl" else: ""),
      controlOf: (if waveRename == wrOwnName: modulePath & "::" & examinedFn else: "")))
    logInfo("axiom_engine", "external subject candidate accepted: " &
      candidateName &
      " eligibility=" & $record.eligibility &
      " obligations=" & $record.generatedObligationCount &
      " nonTrivial=" & $record.nonTrivialObligationCount &
      " source=" & modulePath)
    return ok(true)
  logInfo("axiom_engine", "external subject candidate excluded: " &
    candidateName &
    " eligibility=" & $record.eligibility &
    " rejection=" & rejectionToken(record.rejection) &
    " obligations=" & $record.generatedObligationCount &
    " nonTrivial=" & $record.nonTrivialObligationCount &
    " source=" & modulePath)
  ok(false)

# ---------------------------------------------------------------------------
# VS-2 capability adapters (REGISTRY_SPEC §2.2) — the vtable lives HERE (not
# in external_subject_registry.nim) because the six domain objects it wraps
# are defined in this module; moving it across would create an import cycle.
# ---------------------------------------------------------------------------
type
  CapabilityPayload* = ref object
    ## Adapter-owned parsed projection (REGISTRY_SPEC §2.2): the lane's
    ## domain object, kept UNCHANGED, wrapped once per capability. A
    ## capability's payload exists only after its flip PR installed the
    ## adapter.
    case kind*: ExternalSubjectCapability
    of capConstructedGate: d2*: TomlD2AgentOverlayDomain
    of capArithmeticLaw: bv*: NimLibp2pBytesviewSliceDomain
    of capBodyCarry:
      cout*: Base36CoutOverlayDomain
      sidecar*: SidecarDomain
    of capTermSplice: rem*: Base32RemOverlayDomain
    of capBetaComposition: sizing*: Base36OverlayDomain
    of capJrpcErrclass: jrpc*: JrpcErrclassDomain
    of capTicketWait: ticketWait*: NimLibp2pTicketWaitDomain

  CapabilityAdapter* = object
    ## The per-capability head the registry dispatch loop drives (§2.7).
    ## Every leg wraps the lane's public proc VERBATIM — the lane suites
    ## call those procs unmodified and are the semantic-equivalence proof.
    capability*: ExternalSubjectCapability
    validate*: proc(node: JsonNode): Result[CapabilityPayload, string] {.raises: [].}
    declares*: proc(payload: CapabilityPayload; fnName, modulePath: string): bool {.
      raises: [].}
    routeTarget*: proc(payload: CapabilityPayload; target: string):
      tuple[routed: bool; fnName, modulePath: string] {.raises: [].}
    synthesize*: proc(fnName, modulePath: string; payload: CapabilityPayload;
      resolver: ModuleContentResolver; census: ExternalCandidateCensus;
      subjectRepoRoot: string): Result[bool, string] {.raises: [],
      axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].}

proc bvAdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [].} =
  ## arithmetic-law validate leg: the lane's pure validator, verbatim.
  let domainRes = validateNimLibp2pBytesviewSliceOverlayNode(node)
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capArithmeticLaw, bv: domainRes.get))

func bvAdapterDeclares(payload: CapabilityPayload; fnName, modulePath: string): bool {.
    raises: [].} =
  ## arithmetic-law membership leg: the lane's predicate, verbatim.
  overlayDeclaresLibp2pBytesviewSubject(payload.bv, fnName, modulePath)

proc bvAdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## arithmetic-law routing leg: the lane's canonical + bare routing, verbatim.
  libp2pBytesviewCarrierTargetRouting(target, payload.bv)

proc bvAdapterSynthesize(fnName, modulePath: string; payload: CapabilityPayload;
    resolver: ModuleContentResolver; census: ExternalCandidateCensus;
    subjectRepoRoot: string): Result[bool, string] {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## arithmetic-law synthesize leg: the lane synthesizer, verbatim.
  synthesizeNimLibp2pBytesviewSliceCandidate(fnName, modulePath, resolver,
    payload.bv, census, subjectRepoRoot)

let bvCapabilityAdapter* = CapabilityAdapter(
  capability: capArithmeticLaw,
  validate: bvAdapterValidate,
  declares: bvAdapterDeclares,
  routeTarget: bvAdapterRouteTarget,
  synthesize: bvAdapterSynthesize)

proc d2AdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [].} =
  ## constructed-gate validate leg: the lane's pure validator, verbatim.
  let domainRes = validateTomlD2AgentOverlayNode(node)
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capConstructedGate, d2: domainRes.get))

func d2AdapterDeclares(payload: CapabilityPayload; fnName, modulePath: string): bool {.
    raises: [].} =
  ## constructed-gate membership leg: the lane's predicate, verbatim.
  overlayDeclaresD2AgentSubject(payload.d2, fnName, modulePath)

proc d2AdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## constructed-gate routing leg: the lane's canonical-only routing, verbatim.
  d2AgentCarrierTargetRouting(target, payload.d2)

proc d2AdapterSynthesize(fnName, modulePath: string; payload: CapabilityPayload;
    resolver: ModuleContentResolver; census: ExternalCandidateCensus;
    subjectRepoRoot: string): Result[bool, string] {.raises: [],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## constructed-gate synthesize leg: the lane synthesizer, verbatim.
  synthesizeTomlD2AgentCandidate(fnName, modulePath, resolver,
    payload.d2, census, subjectRepoRoot)

let d2CapabilityAdapter* = CapabilityAdapter(
  capability: capConstructedGate,
  validate: d2AdapterValidate,
  declares: d2AdapterDeclares,
  routeTarget: d2AdapterRouteTarget,
  synthesize: d2AdapterSynthesize)

proc sidecarAdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [].} =
  ## body-carry (sidecar payload) validate leg: the lane's TWO-STAGE pure
  ## validator, verbatim — stage (i) adoption shape + closed grammar
  ## (nim-sidecar-expr-v1), stage (ii) the SpecID recomputed from the loaded
  ## proposition content vs adoption.adoptedSpecHash, byte-exact.
  let domainRes = validateSidecarOverlayNode(node)
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capBodyCarry, sidecar: domainRes.get))

func sidecarAdapterDeclares(payload: CapabilityPayload; fnName,
    modulePath: string): bool {.raises: [].} =
  ## body-carry (sidecar payload) membership leg: the lane's predicate,
  ## verbatim — the exact module+symbol key the adoption pins.
  overlayDeclaresSidecarSubject(payload.sidecar, fnName, modulePath)

func sidecarAdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## body-carry (sidecar payload) routing leg: the nil-equivalent never-routing
  ## stub (REGISTRY_SPEC §2.2) — the lane declares no constructedIrTargets, so
  ## it routes nothing, exactly as the retired lane never appeared in the
  ## target-routing arms.
  (false, "", "")

proc sidecarAdapterSynthesize(fnName, modulePath: string;
    payload: CapabilityPayload; resolver: ModuleContentResolver;
    census: ExternalCandidateCensus; subjectRepoRoot: string): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## body-carry (sidecar payload) synthesize leg: the lane synthesizer,
  ## verbatim — one carrier per adopted proposition over the ORIGINAL body.
  synthesizeNimSidecarCandidates(fnName, modulePath, resolver,
    payload.sidecar, census, subjectRepoRoot)

let sidecarCapabilityAdapter* = CapabilityAdapter(
  capability: capBodyCarry,
  validate: sidecarAdapterValidate,
  declares: sidecarAdapterDeclares,
  routeTarget: sidecarAdapterRouteTarget,
  synthesize: sidecarAdapterSynthesize)

proc coutAdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [].} =
  ## body-carry (C_out payload) validate leg: the lane's pure validator,
  ## verbatim — exactly-3 clauses (`<low> <= <v>`, `<v> <= <high>`,
  ## `<fn>(<v>) >= <K>`), the `claimConstant.K` cross-check, the
  ## `canonicalDecisionVector.L` consistency, and the empty-domain-pin
  ## rejection. K = 2 stays an external observation pinned by the
  ## cross-check — never an engine-side constant (§6.8 contrast).
  let domainRes = validateCoutOverlayNode(node)
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capBodyCarry, cout: domainRes.get))

func coutAdapterDeclares(payload: CapabilityPayload; fnName,
    modulePath: string): bool {.raises: [].} =
  ## body-carry (C_out payload) membership leg: the lane's predicate,
  ## verbatim — the claim symbol the overlay quantifies (decodedLength, not
  ## the buffer-taking decode).
  overlayDeclaresCoutSubject(payload.cout, fnName, modulePath)

func coutAdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## body-carry (C_out payload) routing leg: the nil-equivalent never-routing
  ## stub (REGISTRY_SPEC §2.2) — the lane declares no constructedIrTargets,
  ## so it routes nothing, exactly as the retired lane never appeared in the
  ## target-routing arms.
  (false, "", "")

proc coutAdapterSynthesize(fnName, modulePath: string; payload: CapabilityPayload;
    resolver: ModuleContentResolver; census: ExternalCandidateCensus;
    subjectRepoRoot: string): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## body-carry (C_out payload) synthesize leg: the lane synthesizer,
  ## verbatim — one out-sizing carrier over the ORIGINAL body, the claim
  ## β-spliced to the result slot exactly once, OPEN over the value
  ## parameter (contract §2 — 닫힌 명제 금지), `wrSole` wave rename.
  synthesizeBase36CoutCandidate(fnName, modulePath, resolver,
    payload.cout, census, subjectRepoRoot)

let coutCapabilityAdapter* = CapabilityAdapter(
  capability: capBodyCarry,
  validate: coutAdapterValidate,
  declares: coutAdapterDeclares,
  routeTarget: coutAdapterRouteTarget,
  synthesize: coutAdapterSynthesize)

proc remAdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## term-splice (rem) validate leg: the lane's loader is the validator
  ## (rem validation is inlined in loadBase32RemOverlayDomain — no separate
  ## validateRemOverlayNode exists). The loader is invoked via the runtime
  ## overlay path resolver; on failure the error propagates.
  let domainRes = loadBase32RemOverlayDomain()
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capTermSplice, rem: domainRes.get))

func remAdapterDeclares(payload: CapabilityPayload; fnName,
    modulePath: string): bool {.raises: [].} =
  overlayDeclaresRemSubject(payload.rem, fnName, modulePath)

func remAdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  (false, "", "")

proc remAdapterSynthesize(fnName, modulePath: string;
    payload: CapabilityPayload; resolver: ModuleContentResolver;
    census: ExternalCandidateCensus; subjectRepoRoot: string): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  synthesizeBase32RemRangeCandidate(fnName, modulePath, resolver,
    payload.rem, census, subjectRepoRoot)

let remCapabilityAdapter* = CapabilityAdapter(
  capability: capTermSplice,
  validate: remAdapterValidate,
  declares: remAdapterDeclares,
  routeTarget: remAdapterRouteTarget,
  synthesize: remAdapterSynthesize)

proc sizingAdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## beta-composition (sizing) validate leg: rem validation is inlined in the
  ## loader (loadBase36OverlayDomain). Loader is invoked via runtime path.
  let domainRes = loadBase36OverlayDomain()
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capBetaComposition, sizing: domainRes.get))

func sizingAdapterDeclares(payload: CapabilityPayload; fnName,
    modulePath: string): bool {.raises: [].} =
  overlayDeclaresSubject(payload.sizing, fnName, modulePath)

func sizingAdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  (false, "", "")

proc sizingAdapterSynthesize(fnName, modulePath: string;
    payload: CapabilityPayload; resolver: ModuleContentResolver;
    census: ExternalCandidateCensus; subjectRepoRoot: string): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  synthesizeBase36RelationalCandidate(fnName, modulePath, resolver,
    payload.sizing, census, subjectRepoRoot)

let sizingCapabilityAdapter* = CapabilityAdapter(
  capability: capBetaComposition,
  validate: sizingAdapterValidate,
  declares: sizingAdapterDeclares,
  routeTarget: sizingAdapterRouteTarget,
  synthesize: sizingAdapterSynthesize)

proc jrpcErrclassAdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [].} =
  ## jrpc-errclass validate leg: the lane's TWO-STAGE pure validator —
  ## stage (i) adoption shape + the closed grammar nim-jrpc-errclass-v1 +
  ## the 8-class codomain closure + the mapping partition, stage (ii) the
  ## SpecID recomputed from the loaded content vs adoption.adoptedSpecHash,
  ## byte-exact. Model<->instance consistency is deliberately absent (the
  ## mutation must load — FREEZE §10).
  let domainRes = validateJrpcErrclassOverlayNode(node)
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capJrpcErrclass, jrpc: domainRes.get))

func jrpcErrclassAdapterDeclares(payload: CapabilityPayload; fnName,
    modulePath: string): bool {.raises: [].} =
  ## jrpc-errclass membership leg: the lane's predicate — the governed
  ## module+symbol key, the 13 carrier names included (the d2 lane's
  ## carrier-included membership).
  overlayDeclaresJrpcErrclassSubject(payload.jrpc, fnName, modulePath)

func jrpcErrclassAdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## jrpc-errclass routing leg: the lane's canonical `module::fn` routing
  ## (the d2 shape), verbatim.
  jrpcErrclassCarrierTargetRouting(target, payload.jrpc)

proc jrpcErrclassAdapterSynthesize(fnName, modulePath: string;
    payload: CapabilityPayload; resolver: ModuleContentResolver;
    census: ExternalCandidateCensus; subjectRepoRoot: string): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## jrpc-errclass synthesize leg: the lane synthesizer — one carrier per
  ## pinned boundary instance over the adopted model irIf chain, the
  ## errors-class-v1 harness stamped with the module pin and the mapping's
  ## of-matrix block.
  synthesizeJrpcErrclassCandidates(fnName, modulePath, resolver,
    payload.jrpc, census, subjectRepoRoot)

let jrpcErrclassCapabilityAdapter* = CapabilityAdapter(
  capability: capJrpcErrclass,
  validate: jrpcErrclassAdapterValidate,
  declares: jrpcErrclassAdapterDeclares,
  routeTarget: jrpcErrclassAdapterRouteTarget,
  synthesize: jrpcErrclassAdapterSynthesize)

func ticketWaitAdapterValidate(node: JsonNode): Result[CapabilityPayload, string] {.
    raises: [].} =
  ## ticket-wait validate leg: the lane's pure validator, verbatim.
  let domainRes = validateNimLibp2pTicketWaitOverlayNode(node)
  if domainRes.isErr:
    err(domainRes.error)
  else:
    ok(CapabilityPayload(kind: capTicketWait, ticketWait: domainRes.get))

func ticketWaitAdapterDeclares(payload: CapabilityPayload; fnName,
    modulePath: string): bool {.raises: [].} =
  ## ticket-wait membership leg: the lane's predicate, verbatim.
  overlayDeclaresLibp2pTicketWaitSubject(payload.ticketWait, fnName, modulePath)

func ticketWaitAdapterRouteTarget(payload: CapabilityPayload; target: string):
    tuple[routed: bool; fnName, modulePath: string] {.raises: [].} =
  ## ticket-wait routing leg: the lane's canonical + bare routing, verbatim.
  libp2pTicketWaitCarrierTargetRouting(target, payload.ticketWait)

proc ticketWaitAdapterSynthesize(fnName, modulePath: string;
    payload: CapabilityPayload; resolver: ModuleContentResolver;
    census: ExternalCandidateCensus; subjectRepoRoot: string): Result[bool, string] {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ticket-wait synthesize leg: the lane synthesizer, verbatim.
  synthesizeNimLibp2pTicketWaitCandidate(fnName, modulePath, resolver,
    payload.ticketWait, census, subjectRepoRoot)

let ticketWaitCapabilityAdapter* = CapabilityAdapter(
  capability: capTicketWait,
  validate: ticketWaitAdapterValidate,
  declares: ticketWaitAdapterDeclares,
  routeTarget: ticketWaitAdapterRouteTarget,
  synthesize: ticketWaitAdapterSynthesize)

const ticketWaitRegistryEntryRelPath* = "nim_libp2p_ticket_wait_truncation.json"
  ## The ticket-wait lane's registry identity: shipped flipped from birth,
  ## presence-optional -- an absent document is an explicitly-logged inert
  ## binding, a present-but-invalid one blocks the run fail-closed.

const sidecarRegistryEntryRelPath* = "nim_stew_base36_sidecar.json"
  ## The sidecar member's registry identity (REGISTRY_SPEC §5 PR-3): the
  ## flip gate is per ENTRY, discriminated on the normalized specRelPath,
  ## because body-carry's two members flip in different PRs — the sidecar
  ## member (presence-optional) flipped in PR-3, and the C_out member
  ## (coutRegistryEntryRelPath, presence-mandatory) flips in PR-4 with the
  ## same per-entry discrimination.

const jrpcErrclassRegistryEntryRelPath* = "json_rpc_errcode_class.json"
  ## The jrpc-errclass lane's registry identity (the FREEZE §7 single-source
  ## adoption document): shipped flipped from birth, presence-optional — an
  ## absent document is an explicitly-logged inert binding, a present-but-
  ## invalid one blocks the run fail-closed.

const flippedLaneSpecRelPaths* = [
  "nim_libp2p_bytesview_slice.json",
  "toml_d2_agent_spec.json",
  sidecarRegistryEntryRelPath,
  jrpcErrclassRegistryEntryRelPath,
  ticketWaitRegistryEntryRelPath]
  ## The flipped OPTIONAL lanes' document identities, in flip order (PR-1,
  ## PR-2, PR-3; the jrpc-errclass lane ships flipped from birth): the
  ## absent-document inert log is checked per flipped DOCUMENT — an optional
  ## lane whose file is missing has no registry entry to loop over (§1.3).
  ## PR-4 note: C_out is deliberately NOT listed — it is
  ## presence-MANDATORY, so its document's absence blocks the run
  ## fail-closed (the mandatory-presence check in prepareProofRun), never
  ## an inert log.

const base36RelationalRegistryEntryRelPath* = "base36_sizing_relational_spec.json"
  ## The beta-composition lane's registry identity (REGISTRY_SPEC §5 PR-6):
  ## flipped — dispatched through sizingCapabilityAdapter
  ## (capabilityAdapterFor), presence-mandatory (§1.3).

const base32RemRegistryEntryRelPath* = "nim_stew_base32_rem_spec.json"
  ## The term-splice lane's registry identity (REGISTRY_SPEC §5 PR-5):
  ## flipped — dispatched through remCapabilityAdapter
  ## (capabilityAdapterFor), presence-mandatory (§1.3).

func entryPinWording(entry: RegistryEntry): SubjectPinMismatchWording {.
    raises: [].} =
  ## The blob-mismatch wording the entry's retired lane body logged — the
  ## flip must not change a single diagnostic's voice (REGISTRY_SPEC §6.2):
  ## the sidecar speaks in adoption-record terms, the d2/bv overlays in
  ## overlay terms. `lane` (the specRelPath prefix) is the call site's.
  if entry.specRelPath == sidecarRegistryEntryRelPath:
    spwAdoptionRecord
  elif entry.specRelPath == jrpcErrclassRegistryEntryRelPath:
    spwAdoptionRecord
  else:
    spwOverlayPins

proc capabilityAdapterFor*(entry: RegistryEntry): Option[CapabilityAdapter] {.
    raises: [].} =
  ## The installed adapter per registry ENTRY (REGISTRY_SPEC §5 flip
  ## schedule): all six lanes flipped (PR-1..PR-6), plus the jrpc-errclass
  ## lane shipped flipped from birth. Every entry resolves to its adapter;
  ## none() = no adapter (varint seam — not flipped).
  case entry.capability
  of capArithmeticLaw: some(bvCapabilityAdapter)
  of capConstructedGate: some(d2CapabilityAdapter)
  of capBodyCarry:
    if entry.specRelPath == coutRegistryEntryRelPath:
      some(coutCapabilityAdapter)
    elif entry.specRelPath == sidecarRegistryEntryRelPath:
      some(sidecarCapabilityAdapter)
    else:
      none(CapabilityAdapter)
  of capTermSplice: some(remCapabilityAdapter)
  of capBetaComposition: some(sizingCapabilityAdapter)
  of capJrpcErrclass: some(jrpcErrclassCapabilityAdapter)
  of capTicketWait: some(ticketWaitCapabilityAdapter)

proc laneDispatchEquipped*(entry: RegistryEntry): bool {.raises: [].} =
  ## Whether a prove run dispatches through this registry ENTRY — the
  ## capability-disclosure truth (`ax capability`) and the proposition
  ## rollup's equipped-side predicate. Post-flip (PR-1..PR-6) dispatch is
  ## adapter-only: the legacy sizing/rem cascades are retired, so an entry
  ## is equipped exactly when capabilityAdapterFor resolves its adapter.
  ## The specRelPath arms below are the retired lanes' identity keys —
  ## never decisive post-flip (both entries resolve adapters) — kept from
  ## the flip schedule's original per-entry discrimination (REGISTRY_SPEC
  ## §5).
  ## The engine is the SSOT; consumers project this, never re-derive it.
  capabilityAdapterFor(entry).isSome or
    entry.specRelPath == base36RelationalRegistryEntryRelPath or
    entry.specRelPath == base32RemRegistryEntryRelPath

func mandatoryLaneDiagnostics(specRelPath: string):
    tuple[pinRejected, inertModule, docInvalid, docAbsent, synthUnavailable,
      carrierTarget: string] {.raises: [].} =
  ## The presence-mandatory lanes' rows (C_out PR-4, base32 rem PR-5, base36
  ## sizing PR-6): the lane runs NO pin (§2.4 — mandatory lanes never had
  ## one) and never routes as a target (routeTarget is false), so the
  ## pin-rejected, inert-module and carrier-target rows are never spoken. An
  ## absent DOCUMENT is not an inert log either: the mandatory-presence
  ## check blocks the run with the retired load block's exact fail-closed
  ## line (docAbsent stays empty here).
  case specRelPath
  of coutRegistryEntryRelPath:
    ("",
     "",
     "base36 C_out binding overlay unavailable (fail-closed): ",
     "",
     "base36 C_out overlay candidate synthesis unavailable: ",
     "")
  of base32RemRegistryEntryRelPath:
    ("",
     "",
     "base32 rem binding overlay unavailable (fail-closed): ",
     "",
     "base32 rem overlay candidate synthesis unavailable: ",
     "")
  of base36RelationalRegistryEntryRelPath:
    ("",
     "",
     "base36 sizing binding overlay unavailable (fail-closed): ",
     "",
     "base36 overlay composite synthesis unavailable: ",
     "")
  else:
    ("", "", "", "", "", "")

func flippedLaneDiagnostics(specRelPath: string):
    tuple[pinRejected, inertModule, docInvalid, docAbsent, synthUnavailable,
      carrierTarget: string] {.raises: [].} =
  ## The lane diagnostic identities the retired legacy blocks logged with —
  ## the flip must not change a single logged line (REGISTRY_SPEC §6.2).
  ## One row per flipped lane, keyed off the entry's specRelPath (the
  ## flip gate's own key — body-carry's two members carry different rows).
  ## The three presence-mandatory lanes share one row shape and live in
  ## mandatoryLaneDiagnostics.
  case specRelPath
  of "nim_libp2p_bytesview_slice.json":
    ("nim-libp2p bytesview slice subject pin rejected (fail-closed): ",
     "nim-libp2p bytesview slice governed module not present under this " &
       "subject root — binding inert: ",
     "nim-libp2p bytesview slice overlay unavailable (fail-closed): ",
     "nim-libp2p bytesview slice overlay absent — binding inert " &
       "(presence-optional; two-PR landing, see " &
       "docs/spec/nim_libp2p_bytesview_slice_contract.md)",
     "nim-libp2p bytesview slice carrier synthesis unavailable: ",
     "nim-libp2p bytesview slice carrier-target synthesis unavailable")
  of "toml_d2_agent_spec.json":
    ("toml d2-agent subject pin rejected (fail-closed): ",
     "toml d2-agent governed module not present under this subject root — " &
       "binding inert: ",
     "toml d2-agent binding overlay unavailable (fail-closed): ",
     "toml d2-agent binding overlay absent — binding inert " &
       "(presence-optional; two-PR landing, see " &
       "docs/spec/toml_d2_agent_binding_contract.md)",
     "toml d2-agent overlay carrier synthesis unavailable: ",
     "toml d2-agent overlay carrier-target synthesis unavailable")
  of sidecarRegistryEntryRelPath:
    ("nim sidecar subject pin rejected (fail-closed): ",
     "nim sidecar governed module not present under this subject root — " &
       "binding inert: ",
     "nim sidecar binding overlay unavailable (fail-closed): ",
     "nim sidecar binding overlay absent — binding inert " &
       "(presence-optional; two-PR landing, see " &
       "docs/spec/nim_stew_base36_sidecar_contract.md)",
     "sidecar candidate synthesis unavailable: ",
     "")
  of jrpcErrclassRegistryEntryRelPath:
    ("json-rpc errclass subject pin rejected (fail-closed): ",
     "json-rpc errclass governed module not present under this subject " &
       "root — binding inert: ",
     "json-rpc errclass overlay unavailable (fail-closed): ",
     "json-rpc errclass overlay absent — binding inert (presence-optional; " &
       "see docs/spec/jrpc_errcode_class_binding_contract.md)",
     "json-rpc errclass carrier synthesis unavailable: ",
     "json-rpc errclass carrier-target synthesis unavailable")
  of ticketWaitRegistryEntryRelPath:
    ("nim-libp2p ticket wait subject pin rejected (fail-closed): ",
     "nim-libp2p ticket wait governed module not present under this subject " &
       "root -- binding inert: ",
     "nim-libp2p ticket wait overlay unavailable (fail-closed): ",
     "nim-libp2p ticket wait overlay absent -- binding inert (presence-optional; " &
       "see docs/spec/nim_libp2p_ticket_wait_truncation_contract.md)",
     "nim-libp2p ticket wait carrier synthesis unavailable: ",
     "nim-libp2p ticket wait carrier-target synthesis unavailable")
  of coutRegistryEntryRelPath, base32RemRegistryEntryRelPath,
      base36RelationalRegistryEntryRelPath:
    mandatoryLaneDiagnostics(specRelPath)
  else:
    ("", "", "", "", "", "")

type
  WaveInputs* = object
    ## Everything the wave loop needs from the pre-wave phase, named as one
    ## value so the loop is a routine rather than a 400-line proc body.
    task*: ProofTask
    analysis*: TopologyAnalysis
    sourceRoot*: string
    planPath*: string
    certDir*: string
    contentResolver*: ModuleContentResolver
    internSnapshot*: InternPoolSnapshot
    kernelScope*: KernelScopeInfo
    computeLimit*: int
    externalCandidates*: seq[ExternalIrEntry]
    jrpcErrclassDomain*: Option[JrpcErrclassDomain]
      ## The already-validated jrpc-errclass adoption (registry dispatch
      ## payload) — the SAME parse that synthesized the carriers, threaded to
      ## the conjunction so C is never re-read from a second spec parse.
    targetVkd*: string
    verifiedFuncsInitial*: HashSet[string]
    excludedUnits*: HashSet[string]
    declaredRequired*: seq[string]
    workUnitIdentities*: Table[string, WorkUnitIdentity]
    reuseContext*: ReuseVerificationContext
    preHydratedReuseRows*: seq[OrchestrationNodeReport]
      ## workunit_fingerprint_cas_contract §2.5 Phase 1b (#697): the pre-frontier vault-hydration rows (units that
      ## left the frontier before wave 1). They are primed into the first wave
      ## report so the accounting reducer observes their REUSED basis; a fully
      ## pre-hydrated run has no wave and records them as one observation doc.

  WaveOutcome* = object
    ## What the wave loop produced. An object rather than a tuple: the caller
    ## reads these fields by name, and a 10-field tuple is unreadable there.
    ok*: bool
    errMsg*: string
    report*: ProofReport
    wavesExecuted*: int
    waveReports*: seq[JsonNode]
    dispatchedPerWave*: seq[seq[string]]
    mergedNodeReports*: seq[OrchestrationNodeReport]
    mergedRequestCount*: int
    unitEvidence*: JsonNode
      ## §2.4d display-scope per-unit claim/quartet refs — keyed union by
      ## `modulePath::funcName` (first occurrence, matching observedRows).
      ## ALWAYS a JObject: constructed empty before the wave loop, so a
      ## zero-wave run (empty frontier — e.g. an all-INCAPABLE propositions
      ## run) yields the EMPTY union, never nil. In-memory reference copy
      ## only; never persisted by the wave loop.
    frontier*: seq[SorterNodeId]
    verifiedSet*: VerifiedSet
    discoveredBeyond*: seq[string]
      ## §13.1: later-wave dispatched units outside declaredRequired.
    irPipelineFailures*: seq[string]
      ## §13.1 out-of-scope failure channel, accumulated across waves (deduped,
      ## order-stable): kernel-registry units whose IR verification failed.
      ## They surface in scopeObservability — never in persistFailures (R8).
    differential*: string
      ## Differential observation of this run (run_accounting.
      ## DifferentialObservation vocabulary): "" = no differential lane ran,
      ## "control-unsat" (control carrier observed UNSAT), "control-sat"
      ## (control SAT — the spec-injection indictment, fails the run closed),
      ## "defect-sat/control-unsat" | "defect-sat/control-unobserved".

  WaveStepOutcome* = object
    ## What one wave produced, including the re-hydrated verified set.
    ok*: bool
    errMsg*: string
    report*: ProofReport
    requestCount*: int
    dispatchedIds*: seq[string]
    verifiedSet*: VerifiedSet
    differential*: string

proc wavePayload(inputs: WaveInputs; frontier: seq[SorterNodeId];
                 planPath: string):
    Result[tuple[state: SorterState, requests: seq[OrchestrationProofRequest]], string] {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, TimeEffect, RootEffect].} =
  ## W2: when a selection-derived ExecutionPlan is supplied, the plan is
  ## authoritative — run ONLY plan.selectedUnitIds (umSelected) or the full
  ## frontier (umFull). Fail-closed: an invalid or tampered plan never runs
  ## partial, so every rejection is an error rather than a fallback.
  if planPath.len == 0:
    return topologyFrontierToWorkflowPayload(inputs.analysis, frontier, inputs.sourceRoot)
  let planNodeOpt = readJsonFile(planPath)
  if planNodeOpt.isNone:
    return err("plan file is not valid JSON or unreadable: " & planPath)
  let planOpt = fromJson(planNodeOpt.get())
  if planOpt.isNone:
    return err("plan file is not a valid ExecutionPlan JSON: " & planPath)
  if not verifyPlanDigest(planOpt.get()):
    return err("plan digest verification failed (tampered or regenerated plan): " & planPath)
  if planOpt.get().mode == umFull:
    topologyFrontierToWorkflowPayload(inputs.analysis, frontier, inputs.sourceRoot)
  else:
    payloadsForSelectedUnits(inputs.analysis, planOpt.get().selectedUnitIds, inputs.sourceRoot)

proc promoteVerifiedDependencies(state: var SorterState; verifiedSet: VerifiedSet;
                                 internSnapshot: InternPoolSnapshot;
                                 verifiedAxioms: Table[string, AxiomFormula]) {.raises: [Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Pre-promote verified dependencies into the state so frontier nodes can
  ## resolve their dependency axioms without re-verifying them.
  for node in state.nodes:
    let nodeIdOpt = nodeIdForSorter(internSnapshot, node.id)
    if nodeIdOpt.isSome and verifiedSet.contains(nodeIdOpt.get()):
      let key = sorterNodeIdString(node.id)
      if verifiedAxioms.hasKey(key):
        promoteNodeToVault(state, node.id, verifiedAxioms[key])

proc runOneWave(inputs: WaveInputs; engine: var AxiomEngine; frontier: seq[SorterNodeId];
                verifiedSet: VerifiedSet; dispatchedThisWave: HashSet[string];
                includePreHydratedRows: bool = false): WaveStepOutcome {.
  raises: [Exception, IOEffect], axiomEffect: IOEffect,
  tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## One wave: build the payload (plan-authoritative or full frontier),
  ## pre-promote already-verified dependencies, run the batch, then re-hydrate
  ## the verified set from whatever this wave wrote to the vault.
  let payloadRes = wavePayload(inputs, frontier, inputs.planPath)
  if payloadRes.isErr():
    return WaveStepOutcome(ok: false, errMsg: payloadRes.error)
  var state = payloadRes.get().state
  let requests = payloadRes.get().requests

  let vaultLoadStartMs = getMonoTime().ticks
  let verifiedAxioms = loadVerifiedAxiomsFromProofVault(
    inputs.certDir, inputs.contentResolver, inputs.analysis,
    expectedIdentities = inputs.workUnitIdentities,
    reuseContext = inputs.reuseContext)
  logStage(skCertificate, "", "vault-load-axioms completed", elapsedMs=int((getMonoTime().ticks - vaultLoadStartMs) div 1_000_000))
  promoteVerifiedDependencies(state, verifiedSet, inputs.internSnapshot, verifiedAxioms)

  # §13.1 start-snapshot unification: the IR selection basis is the frozen
  # prepared value — the wave loop never re-derives it from the re-hydrated
  # set mid-run (execution_accounting_contract.md §13.1).

  let verifyRes = runBatchVerification(engine, inputs.task, state, requests,
    topologyAnalysis = inputs.analysis,
    totalSourceFunctions = countKernelFunctions(),
    historicalVerified = verifiedSet.popcount(),
    verifiedFuncs = inputs.verifiedFuncsInitial,
    kernelScope = inputs.kernelScope,
    externalCandidates = inputs.externalCandidates,
    jrpcErrclassDomain = inputs.jrpcErrclassDomain,
    subjectRepoRoot = inputs.sourceRoot,
    targetVkd = inputs.targetVkd,
    certDir = inputs.certDir,
    workUnitIdentities = inputs.workUnitIdentities,
    reuseContext = inputs.reuseContext,
    preHydratedRows = (if includePreHydratedRows:
      inputs.preHydratedReuseRows else: @[]))
  if verifyRes.isErr():
    return WaveStepOutcome(ok: false, errMsg: verifyRes.error)

  var dispatchedIds: seq[string] = @[]
  for dispatchedId in dispatchedThisWave.items:
    dispatchedIds.add(dispatchedId)
  dispatchedIds.sort()

  let rehydrateStartMs = getMonoTime().ticks
  let rehydratedSet = hydrateVerifiedSetFromProofVault(inputs.certDir, inputs.internSnapshot,
    inputs.analysis, inputs.contentResolver, inputs.kernelScope,
    expectedIdentities = inputs.workUnitIdentities,
    reuseContext = inputs.reuseContext)
  logStage(skCertificate, "", "vault-rehydrate completed", elapsedMs=int((getMonoTime().ticks - rehydrateStartMs) div 1_000_000))

  WaveStepOutcome(
    ok: true,
    report: verifyRes.get(),
    requestCount: requests.len,
    dispatchedIds: dispatchedIds,
    # RE-HYDRATE verifiedSet: pick up newly written vault certs from this wave
    verifiedSet: rehydratedSet,
    differential: (block:
      let d = json.parseJson(verifyRes.get().outputJson){"differential"}
      if d.isNil: "" else: d.getStr("")))

proc claimWaveNodes(frontier: seq[SorterNodeId]; attempted: var HashSet[string]): HashSet[string] =
  ## Mark every node in this wave attempted and return the per-wave dispatched
  ## set — the diff of the attempted set before and after the claim. Terminal
  ## outcomes are authoritative, so a node is never attempted twice.
  let before = attempted
  for nid in frontier:
    attempted.incl(sorterNodeIdString(nid))
  attempted - before

func recordDiscoveredBeyond(dispatchedIds: seq[string]; declaredSet: HashSet[string];
                            discovered: var seq[string]) {.raises: [].} =
  ## §13.1: later-wave dispatched units outside declaredRequired are
  ## dependency-fixpoint discovery — accumulated (deduped, order-stable) for
  ## the scopeObservability report channel.
  for dispatchedId in dispatchedIds.items:
    if dispatchedId notin declaredSet and dispatchedId notin discovered:
      discovered.add(dispatchedId)

proc scopeFilteredFrontier(frontier: seq[SorterNodeId];
                           excludedUnits: HashSet[string]): seq[SorterNodeId] {.raises: [].} =
  ## §13.1 frozen scope policy: frontier recomputation respects the start
  ## eligibility classification — a unit the gate excluded at start never
  ## re-enters a later wave (execution_accounting_contract.md §13.1).
  frontier.filterIt(sorterNodeIdString(it) notin excludedUnits)

proc runVerificationWaves(inputs: WaveInputs; engine: var AxiomEngine;
                           initialFrontier: seq[SorterNodeId];
                           initialVerifiedSet: VerifiedSet): WaveOutcome {.
  raises: [Exception, IOEffect], axiomEffect: IOEffect,
  tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## ── WAVE LOOP: iterate until DiscoveryFixedPoint (frontier empty) ──
  ## Break when the frontier is empty (DiscoveryFixedPoint), also guarded with a
  ## sane max-iterations bound (64) to prevent infinite loops, logging if hit.
  ## The post-loop code (crossValidation, report merge, persist, ASI) runs ONCE
  ## after the loop, over the accumulated inputs — never the last wave alone.
  const waveMaxIterations = 64
  var frontier = initialFrontier
  var verifiedSet = initialVerifiedSet
  # §2.4d invariant (see WaveOutcome.unitEvidence): the keyed union starts
  # as an EMPTY JObject at construction — a zero-wave run must still hand
  # consumers (keys()/pairs() iteration in appendDisplayAndPersist) a
  # JObject; nil is never a state of this field.
  result.unitEvidence = newJObject()

  # Closure-loop termination: a node is attempted at most once. Nodes whose
  # verification ends terminal (e.g. no_obligation) never enter verifiedSet, so
  # without this filter the frontier would recompute the same nodes forever
  # (starvation). Attempted nodes are excluded from subsequent waves; newly
  # eligible nodes (deps verified by a prior wave) are still picked up.
  var attempted: HashSet[string] = initHashSet[string]()
  # §13.1: declared-vs-discovered lookup — later-wave dispatched units outside
  # the declared set are dependency-fixpoint discovery (discoveredBeyond).
  var declaredSet = initHashSet[string]()
  for declaredId in inputs.declaredRequired.items:
    declaredSet.incl(declaredId)
  # X1 canonical boundary (DEBT#458): the loop ACCUMULATES per-wave canonical
  # inputs — wave reports, per-wave dispatched unit sets, merged node reports
  # and the merged request count.
  # --target contract: exactly the selected target node(s), single wave (the
  # verify-contract-release-e2e-full gate asserts "target node not exactly 1"
  # must not fire). Closure-complete looping applies ONLY to untargeted (Full)
  # runs.
  while (frontier.len > 0 or result.wavesExecuted == 0) and
        not (inputs.task.target.len > 0 and result.wavesExecuted >= 1):
    if frontier.len == 0 and result.wavesExecuted > 0:
      break  # DiscoveryFixedPoint: no new candidates to verify
    if result.wavesExecuted >= waveMaxIterations:
      logInfo("axiom_engine", "WAVE_MAX_ITERATIONS_REACHED: frontier not empty after " & $waveMaxIterations & " waves")
      break

    # Exclude nodes already attempted in a prior wave (terminal outcomes are
    # authoritative; never re-attempt them).
    frontier = frontier.filterIt(sorterNodeIdString(it) notin attempted)
    if frontier.len == 0:
      # DiscoveryFixedPoint: nothing new to verify this round. A targeted run
      # whose governed routing populated external candidates despite an empty
      # selection (carrier standalone target — constructed IR has no
      # subject-parse presence) still owes its single --target wave: the
      # candidates verify through the external-candidates lane alone.
      if not (inputs.task.target.len > 0 and inputs.externalCandidates.len > 0):
        # workunit_fingerprint_cas_contract §2.5 Phase 1b (#697): a fully pre-hydrated run has no execution wave,
        # but its pre-frontier rows are the run's only observation evidence.
        # Record them as one (empty-dispatched) observation report so the
        # accounting reducer sees the REUSED basis instead of the units
        # vanishing from the run. No solver/batch is invoked here.
        # Fail-closed: --fresh never primes, and only rows carrying a complete
        # verified reuse basis are observed (never a speculative reuse row).
        var verifiedRows: seq[OrchestrationNodeReport] = @[]
        if not inputs.task.fresh:
          for row in inputs.preHydratedReuseRows:
            if hasVerifiedReuseBasis(row):
              verifiedRows.add(row)
        if verifiedRows.len > 0:
          var preHydratedReport = OrchestrationReport()
          preHydratedReport.nodeReports = verifiedRows
          preHydratedReport.executionStats.cacheHitCount = verifiedRows.len
          result.waveReports.add(jsonFromOrchestrationReport(
            preHydratedReport, countKernelFunctions()))
          result.dispatchedPerWave.add(@[])
          result.mergedNodeReports.add(verifiedRows)
        break

    inc result.wavesExecuted
    # Per-wave dispatched set = the diff of the attempted set (snapshot
    # before/after this wave) — X1 canonical boundary input.
    let dispatchedThisWave = claimWaveNodes(frontier, attempted)

    let step = runOneWave(inputs, engine, frontier, verifiedSet,
      dispatchedThisWave, includePreHydratedRows = result.wavesExecuted == 1)
    if not step.ok:
      result.errMsg = step.errMsg
      return result

    # X1 canonical boundary: collect this wave's report + dispatched set.
    result.report = step.report
    let waveDoc = json.parseJson(step.report.outputJson)
    if not inputs.task.attemptCapture.isNil and step.report.exitCode == CliOutcome.INTERNAL_ERROR.exitCode():
      result.errMsg = "selected attempt did not complete: a proof wave reported an internal error"
      return
    result.waveReports.add(waveDoc)
    # §13.1 out-of-scope failure channel: accumulate the wave's
    # irPipelineFailures (deduped, order-stable) for scopeObservability.
    let irFailuresNode = waveDoc{"irPipelineFailures"}
    if not irFailuresNode.isNil:
      for f in irFailuresNode.items:
        let s = f.getStr("")
        if s.len > 0 and s notin result.irPipelineFailures:
          result.irPipelineFailures.add(s)
    # Differential observation accumulation: a control SAT is the strongest
    # fact (fail-closed indictment), else a control UNSAT observation sticks.
    if step.differential == "control-sat":
      result.differential = "control-sat"
    elif step.differential == "control-unsat" and result.differential.len == 0:
      result.differential = "control-unsat"
    result.dispatchedPerWave.add(step.dispatchedIds)
    result.mergedNodeReports.add(step.report.orchestrationNodeReports)
    result.mergedRequestCount += step.requestCount
    # §2.4d display-scope refs — keyed union across waves (first occurrence,
    # the same merge algebra as collectObservedRows).
    let ueNode = waveDoc{"unitEvidenceRefs"}
    if not ueNode.isNil and ueNode.kind == JObject:
      for k, v in ueNode:
        if not result.unitEvidence.hasKey(k):
          result.unitEvidence[k] = v
    verifiedSet = step.verifiedSet

    # §13.1: later-wave dispatched units outside declaredRequired are
    # dependency-fixpoint discovery (scopeObservability channel).
    if result.wavesExecuted >= 2:
      recordDiscoveredBeyond(step.dispatchedIds, declaredSet, result.discoveredBeyond)

    # RECOMPUTE frontier with the same args as the initial call
    frontier = computeVerifiedFrontier(inputs.analysis, verifiedSet, inputs.internSnapshot,
      inputs.computeLimit, inputs.kernelScope, subjectMode = externalSubjectMode)
    frontier = scopeFilteredFrontier(frontier, inputs.excludedUnits)

  result.ok = true
  result.frontier = frontier
  result.verifiedSet = verifiedSet

proc makeSubjectResolver(sourceRoot: string; cache: Table[string, string]): ModuleContentResolver {.
  raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## WP4-a B-5b: subject-scoped resolver for the external materialization path.
  ## It OWNS the subject root and decides source location by resolving
  ## modulePath against sourceRoot — never against process CWD. The shared
  ## cache-only contentResolver remains separate for the Axiom-support hydration
  ## path, keeping support vs subject source acquisition independent.
  result = proc(modulePath: string): Option[string] {.raises: [].} =
    # 1) fast path: content already loaded by the topology scan.
    let cached = cache.getOrDefault(modulePath, "")
    if cached.len > 0:
      return some(cached)
    # 2) disk path: resolve against the subject root (never CWD).
    let absPath = if len(sourceRoot) > 0: sourceRoot / modulePath else: modulePath
    try:
      if fileExists(absPath):
        let content = readFile(absPath)
        if content.len > 0:
          return some(content)
    except CatchableError:
      discard  # axiom:best-effort(subject source read failure is non-fatal; resolver falls through to none(string))
    none(string)

proc resolveScopeLockPath(): string {.raises: [Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## §10: kernel scope lock follows the AXIOM repo (state identity), not the
  ## subject. Single canonical resolution (productization contract §1b): the
  ## seeded `$AXIOM_STATE_DIR/data` copy wins, then the resolved repo/bundle
  ## root, then the legacy CWD-relative path. The root fallback is new but is
  ## the §1b seed semantics shared with `ax report`/`ax baseline`; the CWD tail
  ## preserves the old zero-diff path when neither state nor root lock exists.
  let stateDir = getEnv("AXIOM_STATE_DIR", "").strip()
  resolveEffectiveScopeLockPath(stateDir, resolveRepoRoot(), getCurrentDir())

proc buildNodeIndices(analysis: TopologyAnalysis):
    tuple[fnIdx, moduleIdx: Table[string, string]] =
  ## Node function/module index used by the eligibility classification.
  result.fnIdx = initTable[string, string]()
  result.moduleIdx = initTable[string, string]()
  for n in analysis.state.nodes:
    let nid = sorterNodeIdString(n.id)
    result.fnIdx[nid] = n.functionName
    result.moduleIdx[nid] = n.modulePath

proc logSelectionSummaryImpl(target: string; preEligibilityFrontier: seq[SorterNodeId];
                             preSelectLen, postSelectLen: int) {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Log what the --target filter and the eligibility gate each removed.
  if target.len > 0:
    var targetMatches: seq[SorterNodeId] = @[]
    for nodeId in preEligibilityFrontier:
      if sorterNodeIdString(nodeId).contains(target):
        targetMatches.add(nodeId)
    if targetMatches.len == 0:
      logInfo("axiom_engine", "--target=" & target & " not found in frontier")
    else:
      logInfo("axiom_engine", "--target filter: " & $targetMatches.len & " node(s) match '" & target & "'")
  if postSelectLen < preSelectLen:
    logInfo("axiom_engine", "frontier eligibility gate: excluded " & $(preSelectLen - postSelectLen) &
      " non-proof-candidate candidate(s); eligible=" & $postSelectLen)

template logSelectionSummary*(target: string;
    preEligibilityFrontier: seq[SorterNodeId];
    preSelectLen, postSelectLen: int): untyped =
  logSelectionSummaryImpl(target, preEligibilityFrontier, preSelectLen,
    postSelectLen)

proc rankBySelectionScore(frontier: var seq[SorterNodeId]; selState: NodeSelectionState) {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Ranked selection: re-order frontier by selection score (least-selected
  ## first). Score(s) = 1 / (Count(s) + 1), so nodes selected fewer times get
  ## higher priority. WP2-a: same state routing for ranked-selection cache.
  if frontier.len <= 1:
    return
  type ScoredNode = object
    nodeId: SorterNodeId
    score: float
  var scored: seq[ScoredNode] = @[]
  for nodeId in frontier:
    let nid = sorterNodeIdString(nodeId)
    scored.add(ScoredNode(nodeId: nodeId, score: computeScore(selState.counts.getOrDefault(nid, 0))))
  scored.sort(proc(a, b: ScoredNode): int =
    let sc = cmp(b.score, a.score)
    if sc != 0: return sc
    cmp(sorterNodeIdString(a.nodeId), sorterNodeIdString(b.nodeId))
  )
  frontier.setLen(0)
  for s in scored:
    frontier.add(s.nodeId)
  logInfo("axiom_engine", "ranked selection: reordered " & $frontier.len & " nodes by score")

proc analyzeSubjectSource(sourceRoot: string; queueLimit: int; explicit: bool):
    Result[TopologyCliAnalysisBundle, string] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## QueueLimit ADT: resolve() returns Positive (never 0). No magic number
  ## interpretation — unlimited vs capped is pattern-matched by the caller.
  let topoStartMs = getMonoTime().ticks
  logInfo("axiom_engine", "analyzing topology...")
  let res = analyzeTopologySourceRoot(sourceRoot, queueLimit = queueLimit,
    queueLimitExplicit = explicit, diagnosisDepth = 0, diagnosisDepthExplicit = false)
  if res.isOk():
    let topoElapsedMs = int((getMonoTime().ticks - topoStartMs) div 1_000_000)
    logStage(skTopology, "", "topology scan completed", elapsedMs=topoElapsedMs)
    logInfo("axiom_engine", "topology: " & $res.get().sourceFileCount & " files, " &
      $res.get().analysis.verificationQueue.len & " candidates")
  res

proc buildPreLoopReport(bundle: TopologyCliAnalysisBundle; frontier: seq[SorterNodeId];
                        census: ExternalCandidateCensus): JsonNode {.raises: [Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The report skeleton written before the wave loop.
  result = jsonFromTopologyFrontier(bundle.analysis, bundle.diagnoses, frontier,
    bundle.sourceFileCount, bundle.effectiveDiagnosisDepth)
  # UniverseRegistry: inject totalSourceFunctions into initial proof state
  result["summary"]["totalSourceFunctions"] = %countKernelFunctions()
  # Record the eligibility class for every classified external candidate, then
  # let the selected proof frontier take precedence. A no-obligation target has
  # no proof-frontier node, so without the census rows its unit would vanish and
  # the run could never project PASS(NO_OBLIGATION).
  var eligibilityObj = censusEligibilityMap(census.records, block:
    var bindings: seq[CarrierBinding]
    for e in census.eligible:
      if e.funcDef.name.len > 0 and e.funcDef.name != e.entry.name:
        bindings.add(CarrierBinding(
          carrier: e.entry.sourcePath & "::" & e.funcDef.name,
          examined: e.entry.sourcePath & "::" & e.entry.name))
    bindings)
  for f in frontier:
    eligibilityObj[sorterNodeIdString(f)] = %("elProofCandidate")
  result["eligibility"] = eligibilityObj
  # Candidacy census — the machine-readable answer to "did the canonical
  # obligation authority derive a NON-TRIVIAL obligation from the external
  # subject?". terminal == NO_ELIGIBLE_OBLIGATION is a publishable finding: a
  # zero solverInvocationCount under that terminal is the measured outcome, not
  # a verification failure.
  result["census"] = censusToJson(buildCandidacyCensus(census.records))
  # DEBT#529: the explicit carrier-to-examined-symbol binding the wave-facing
  # entries carry. `census.records`/`proofCandidates` use the carrier identity;
  # `runAccounting` units use the examined identity. This binding lets a
  # census-keyed consumer answer "did carrier X execute?" from the run state
  # alone (the vault manifest row carries the same pair + irHash).
  var carrierBindings = newJArray()
  for e in census.eligible:
    if e.funcDef.name.len > 0 and e.funcDef.name != e.entry.name:
      carrierBindings.add(%*{
        "modulePath": e.entry.sourcePath,
        "examined": e.entry.name,
        "carrier": e.funcDef.name
      })
  if carrierBindings.len > 0:
    result["census"]["carrierBindings"] = carrierBindings

proc buildPreRunContext(reportJson: JsonNode): JsonNode {.raises: [Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ── PreRunContext: immutable pre-loop skeleton snapshot (X1 canonical boundary) ──
  ## Captured BEFORE the wave loop; passed as the second input to the pure
  ## report projections (renderLegacyReport / renderPersist). NOT stored in
  ## RunResult. The pre-loop persist creates the PreRunContext on disk.
  result = newJObject()
  for preRunKey in ["diagnostics", "verificationQueue", "structuralBottlenecks",
                    "repairPriorityDependencies", "eligibility", "census", "summary",
                    "declaredRequired"]:
    let preRunVal = reportJson{preRunKey}
    if not preRunVal.isNil:
      result[preRunKey] = preRunVal

type
  PreparedRun* = object
    ## Everything the post-selection pipeline needs, resolved once before the
    ## wave loop: the vault identity, the frozen intern snapshot, the initial
    ## frontier, and the report skeleton that is persisted before any wave runs.
    analysis*: TopologyAnalysis
    sourceRoot*: string
    certDir*: string
    internSnapshot*: InternPoolSnapshot
    contentResolver*: ModuleContentResolver
    kernelScope*: KernelScopeInfo
    verifiedSet*: VerifiedSet
    universeDigestStart*: string
    computeLimit*: int
    frontier*: seq[SorterNodeId]
    preEligibilityFrontier*: seq[SorterNodeId]
    census*: ExternalCandidateCensus
    subjectRegistry*: ExternalSubjectRegistry
      ## VS-2 PR-6: the external-subject registry, loaded ONCE per run
      ## (REGISTRY_SPEC §2.3) — the authoritative dispatch input for ALL
      ## six lanes (arithmetic-law PR-1, constructed-gate PR-2, body-carry
      ## PR-3/PR-4, term-splice PR-5, beta-composition PR-6).
    registryPayloads*: seq[tuple[specRelPath: string, payload: CapabilityPayload]]
      ## Pre-validated adapter payloads for the flipped, PIN-ACTIVE entries
      ## (§2.3 rule 3, §2.4): an entry absent from here (absent document, or
      ## pin-inert on this run's subject root) is skipped by the dispatch
      ## loop — the explicitly-logged inert binding.
    adoptedSpecRefs*: seq[tuple[unitKey, specRelPath, specId: string]]
      ## Display v3: the dispatch-winner lane's explicit overlay identity,
      ## recorded per dispatched unit where dispatch already decided
      ## (synthesis success / routing success) — `unitKey` is
      ## `modulePath & "::" & fnName`, the unit-evidence row key. A RECORD
      ## of the dispatch decision, never a priority recomputation; the
      ## display consumes it to resolve each unit's adoptedSpecRef.
    specSelections*: seq[SelectedSpec]
      ## The single frozen submission->adoption selection record (frozen at
      ## prepare after dispatch authorization): one entry per adopted overlay
      ## binding submittedSpecId/submittedSpecDigest to adoptedSpecId/
      ## adoptedSpecRelPath/adoptedSpecDigest. Consumed by the display
      ## proposition rollup and the persisted proposals metadata; never a
      ## second priority recomputation.
    propositionIntake*: PropositionIntake
      ## BYOA 5.1: the run's accepted propositions intake (empty = no
      ## --proposals run). The display rollup's capability facts come from
      ## here (intake seeds) plus the adoptedSpecRefs records above
      ## (LANE_NOT_EQUIPPED = a capable proposition with no record).
    selState*: NodeSelectionState
    cacheDir*: string
    engine*: AxiomEngine
    reportJson*: JsonNode
    preRun*: JsonNode
    statePath*: string
    fresh*: bool
      ## --fresh intent as persisted, NON-AUTHORITATIVE marker: it records the
      ## invocation's reuse-bypass request. It never contributes to a verdict;
      ## the verdict tool derives freshness from runAccounting (satisfiedByReused)
      ## and treats this marker only as a declaration cross-check.
    targetVkd*: string
      ## §13.1 start-snapshot unification: the VKD baseline is read ONCE at
      ## prepare; the IR selection consumes the frozen value, never a re-read.
    verifiedFuncsInitial*: HashSet[string]
      ## §13.1: the IR selection basis, collected once from the prepared
      ## verifiedSet — the wave loop never re-derives it mid-run.
    excludedUnits*: HashSet[string]
      ## §13.1 frozen scope policy: node IDs the eligibility gate excluded at
      ## start; frontier recomputation can never re-admit them.
    declaredRequired*: seq[string]
      ## §13.1: the post-eligibility declared frontier (sorted node IDs),
      ## frozen at start and carried by the pre-run document.
    discoveredBeyond*: seq[string]
      ## §13.1: units dispatched in a later wave that declaredRequired did not
      ## declare (dependency-fixpoint discovery), accumulated post-start.
    workUnitIdentities*: Table[string, WorkUnitIdentity]
      ## Per-subject full identity captured ONCE from the subject root, keyed
      ## `modulePath::functionName`. Missing => no reuse (fail-closed).
    reuseContext*: ReuseVerificationContext
      ## Measured execution context paired with `workUnitIdentities`.
    preHydratedReuseRows*: seq[OrchestrationNodeReport]
      ## workunit_fingerprint_cas_contract §2.5 Phase 1b (#697): one reuse row per unit accepted by
      ## pre-frontier vault hydration. Carried to the first wave / zero-wave
      ## observation doc so the reducer accounts the unit.

func registryPayloadFor(prepared: PreparedRun; specRelPath: string): Option[CapabilityPayload] {.
    raises: [].} =
  ## The pre-validated payload of one registry entry; none = the entry is
  ## inactive on this run's tree (absent document or pin-inert — see
  ## `registryPayloads`), so the dispatch loop must skip it.
  for candidate in prepared.registryPayloads:
    if candidate.specRelPath == specRelPath:
      return some(candidate.payload)
  none(CapabilityPayload)

func registryEntryRawFor(prepared: PreparedRun;
    specRelPath: string): Option[JsonNode] {.raises: [].} =
  ## The registry entry's OWN raw document (§2.8): the direct consumers
  ## (probeSubjectIdentity / buildBugVerdictDisplayJson) read THIS node —
  ## same JSON, one authority, no second file read. none = the entry is
  ## absent (the consumers' fail-soft postures take over).
  for entry in prepared.subjectRegistry.entries:
    if entry.specRelPath == specRelPath:
      return some(entry.raw)
  none(JsonNode)

func adoptedSpecRefFor*(prepared: PreparedRun; unitKey: string):
    Option[tuple[specRelPath, specId: string]] {.raises: [].} =
  ## The per-unit adopted overlay identity (display v3): the FIRST record
  ## for the key wins — the dispatch-winner lane's own binding, recorded at
  ## dispatch time. none = the unit is ungoverned (no display block).
  for adopted in prepared.adoptedSpecRefs:
    if adopted.unitKey == unitKey:
      return some((specRelPath: adopted.specRelPath,
        specId: adopted.specId))
  none(tuple[specRelPath, specId: string])

func evidenceEstablishedFor(runResult: CanonicalRunResult;
    unitEvidence: JsonNode; governedKeys: seq[string]): bool {.
    raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Replay-confirmed disproof evidence (§17 rule 1 basis gate): the governed
  ## evidence carrier (`governedKeys` — the exact set `appendDisplayAndPersist`
  ## projects into `findingEvidence`: unitEvidence keys resolving to an adopted
  ## spec entry) must be non-empty and EVERY unit's §2.4d conjunction must hold
  ## (`machineEstablishedOf(collectUnitQuartet(...))` — the SAME producer the
  ## display + findingEvidence persistence consume). A cvUnresolved/cvSpurious
  ## demotion leaves counterExample empty → the quartet never completes →
  ## false → VDA emits FAIL/NONE, never a claimed DISPROVED. All-carrier (not
  ## any) so a state with any `machineEstablished=false` unit never coexists
  ## with DISPROVED and the CI diagnostic pairing (unit.unresolved,
  ## basis=DISPROVED) is impossible; the read path applies the identical
  ## all-entry check over `findingEvidence`.
  if governedKeys.len == 0:
    return false
  for key in governedKeys:
    let leg = collectUnitQuartet(runResult, unitEvidence, key)
    if not machineEstablishedOf(leg):
      return false
  true

proc buildCanonicalRunOutcome(eligibilityObj, censusObj: JsonNode; waves: WaveOutcome;
                              universeDigestStart: string;
                              reuseContext: ReuseVerificationContext;
                              subjectBound: bool = true;
                              governedEvidenceKeys: seq[string] = @[];
                              claimOutputs: JsonNode = nil): CanonicalRunResult {.
  raises: [Exception], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## ── X1 canonical boundary: CanonicalRunResult ──
  ## The canonical reducer runs over ALL wave reports (DEBT#458 closed); the
  ## legacy report, the state file and the TrustCommit projection are pure
  ## projections of (CanonicalRunResult, PreRunContext) — the last-wave
  ## document is never a data source anywhere.
  ##
  ## Plan 1 — Authority Unification (INV-X1 inversion): per-row REUSED
  ## re-verification context (current pinned identity values) + condition (d)
  ## artifact content re-verification on every read feed the reducer; the
  ## run-level verdict is decided by VerificationDecisionAuthority ONLY
  ## (run_accounting preserves raw state and never derives a gate verdict).
  let runAccountingStartMs = getMonoTime().ticks
  verifyReuseArtifacts(waves.waveReports)
  result = buildCanonicalRunResult(waves.waveReports, eligibilityObj,
    waves.dispatchedPerWave, reuseContext)
  # Claim-path accounting units participate in runAccounting before VDA decides
  # the outcome; the raw completeness projection is refreshed against the
  # claim-aware required unit set.
  applyClaimOutputs(result, claimOutputs, eligibilityObj)
  let censusComplete = not censusObj.isNil and censusObj.kind == JObject and
    censusObj.hasKey("candidateCount") and censusObj["candidateCount"].getInt(0) > 0 and
    censusObj.hasKey("terminal") and
    censusObj["terminal"].getStr("") != CensusTerminalNoExternalCandidate
  let noObligationProvenance = NoObligationProvenance(
    universeEnumerated: censusComplete and not eligibilityObj.isNil and
                        eligibilityObj.kind == JObject and eligibilityObj.len > 0,
    source: "canonical_ogr_eligibility")
  let factGateActive = result.executionEvidence.blockedNodes.len > 0
  let evidenceEstablished = evidenceEstablishedFor(result, waves.unitEvidence,
    governedEvidenceKeys)
  # Differential observation composition (adopted_model_observation_contract
  # §2.6 criterion 6, §4 row 3): a control SAT is the fail-closed indictment;
  # otherwise a control UNSAT observed beside a replay-confirmed disproof is
  # distinguishable from one where the control was not observed.
  var differential = parseDifferential(waves.differential)
  if differential in {doControlUnsat, doDefectSatControlUnsat}:
    differential =
      if evidenceEstablished: doDefectSatControlUnsat
      else: doControlUnsat
  elif differential == doNone and evidenceEstablished:
    differential = doDefectSatControlUnobserved
  let runOutcome = evaluateRunOutcome(result.runAccounting, noObligationProvenance,
    factGateActive, subjectBound, evidenceEstablished, differential, claimOutputs)
  result.runOutcome = runOutcome  ## single verdict assignment — VDA only (INV-X1)
  let canonicalDigest = canonicalRunDigest(result)

  # Canonical WARN (from RunResult ONLY — never legacy/last-wave/trajectory).
  if result.runAccounting.contestedCount > 0 or result.runAccounting.unsatisfiedCount > 0:
    logWarn("axiom_engine", "canonical run accounting: contestedCount=" &
      $result.runAccounting.contestedCount & " ∨ unsatisfiedCount=" &
      $result.runAccounting.unsatisfiedCount & " ⇒ GateVerdict=" &
      $gateVerdictProjection(runOutcome) & " (fail-closed; see reportJson.runOutcome)")

  # Trajectory reference record — ONE record post-reducer (skRunAccounting).
  # Existing streaming records stay untouched (nightly verify_trajectory keeps
  # passing: it asserts skSwat/skReport presence only).
  logStage(skRunAccounting, "", "canonical run accounting", elapsedMs=int((getMonoTime().ticks - runAccountingStartMs) div 1_000_000), extra = %*{
    "event": %*{"type": "run_result"},
    "canonicalRunDigest": canonicalDigest,
    "runAccountingDigest": sha256Hex($result.runAccounting.toJson()),
    "runOutcomeDigest": sha256Hex($runOutcomeToJson(runOutcome)),
    "gateVerdict": $gateVerdictProjection(runOutcome),
    "verdict": $runOutcome.verdict,
    "basis": $runOutcome.basis,
    "universeDigestRef": universeDigestStart
  })

proc recordSelectionOutcome(selState: var NodeSelectionState; cacheDir: string;
                            reportJson: JsonNode; frontier: seq[SorterNodeId]) {.
  raises: [CatchableError], axiomEffect: IOEffect,
  tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Record ASI + selection counts for the next run's ranked selection.
  try:
    let asiVal = reportJson{"summary"}{"asi"}.getFloat(0.0)
    let asiRatio = initAsiRatio(asiVal).get(defaultAsiRatio())
    recordAsi(selState, asiRatio)
    var selectedIds: seq[string] = @[]
    for nodeId in frontier:
      selectedIds.add(sorterNodeIdString(nodeId))
    incrementCount(selState, selectedIds)
    saveSelectionState(selState, cacheDir)
  except CatchableError:
    discard  # axiom:best-effort(ioboundary catch)

proc buildInternSnapshot(bundle: TopologyCliAnalysisBundle): InternPoolSnapshot =
  ## Pre-intern every source node ID so downstream workers receive an immutable
  ## snapshot and never need to mutate the pool.
  var internPool = initInternPool(bundle.analysis.verificationQueue.len)
  for node in bundle.analysis.state.nodes:
    discard nodeIdForSorter(internPool, node.id)
  freezeInternPool(internPool)

proc buildCacheResolver(cache: Table[string, string]): ModuleContentResolver =
  ## Cache-only resolver for the Axiom-support hydration path: content the
  ## topology scan already loaded, and nothing else. The subject resolver
  ## (makeSubjectResolver) is the only one allowed to touch disk.
  result = proc(modulePath: string): Option[string] {.raises: [], noSideEffect.} =
    let content = cache.getOrDefault(modulePath, "")
    if content.len > 0:
      return some(content)
    none(string)

func canonicalTargetRefusal(target: string; frontierLen: int): string {.raises: [].} =
  ## WP4-e: canonical ``module::function`` targets are fail-closed. A canonical
  ## target that resolves to zero nodes is NotFound; one that resolves to more
  ## than one node is Ambiguous. In both cases selection is empty, and instead of
  ## silently falling back to the full frontier we surface an explicit error so a
  ## typo'd or overloaded canonical target can never trigger an unrequested
  ## project-wide verification. Empty string = no refusal.
  if target.len > 0 and target.contains("::") and frontierLen == 0:
    return "--target " & target &
      " resolved to no frontier nodes (NotFound or Ambiguous). " &
      "Canonical targets require exactly one match; 0 matches = NotFound, >1 = Ambiguous. " &
      "Refuse to run an implicit full-frontier verification on a canonical target."
  ""

proc loadRankedSelectionState(): tuple[state: NodeSelectionState, cacheDir: string] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## WP2-a: same state routing for ranked-selection cache.
  let cacheDir = stateJoin(".axiom", "cache")
  (loadSelectionState(cacheDir), cacheDir)

func jrpcErrclassPayloadOf(prepared: PreparedRun): Option[JrpcErrclassDomain] {.
    raises: [].} =
  ## The registry's already-validated jrpc-errclass adoption payload — the
  ## SAME parse that synthesized the carrier fleet. Threading this value (not
  ## re-reading the overlay) keeps the conjunction and the model on one
  ## hash-bound source for the whole run.
  for entry in prepared.registryPayloads:
    if entry.specRelPath == jrpcErrclassRegistryEntryRelPath and
        entry.payload.kind == capJrpcErrclass:
      return some(entry.payload.jrpc)
  none(JrpcErrclassDomain)

func makeWaveInputs(prepared: PreparedRun; task: ProofTask; planPath: string): WaveInputs {.raises: [].} =
  ## Everything the wave loop reads, in one value. §13.1: the frozen start
  ## snapshot fields ride along — the loop never re-derives them.
  WaveInputs(
    task: task,
    analysis: prepared.analysis,
    sourceRoot: prepared.sourceRoot,
    planPath: planPath,
    certDir: prepared.certDir,
    contentResolver: prepared.contentResolver,
    internSnapshot: prepared.internSnapshot,
    kernelScope: prepared.kernelScope,
    computeLimit: prepared.computeLimit,
    externalCandidates: prepared.census.eligible,
    jrpcErrclassDomain: jrpcErrclassPayloadOf(prepared),
    targetVkd: prepared.targetVkd,
    verifiedFuncsInitial: prepared.verifiedFuncsInitial,
    excludedUnits: prepared.excludedUnits,
    declaredRequired: prepared.declaredRequired,
    workUnitIdentities: prepared.workUnitIdentities,
    reuseContext: prepared.reuseContext,
    preHydratedReuseRows: prepared.preHydratedReuseRows
  )

proc buildPostLoopProjections(closureJson, crossValidationJson,
                              leanVerifyJson: JsonNode;
                              scopeObservability: JsonNode = newJObject()): JsonNode =
  ## Post-loop projections (closure / crossValidation / leanVerify).
  ## §13.1: scopeObservability carries the out-of-scope failure channel
  ## (irPipelineFailures) and the dependency-fixpoint discovery record
  ## (discoveredBeyond) into the rendered document — separate from the
  ## subject outcome axes, never silently swallowed (§0.9).
  result = newJObject()
  result["closure"] = closureJson
  result["crossValidation"] = crossValidationJson
  result["leanVerify"] = leanVerifyJson
  result["scopeObservability"] = scopeObservability

proc hydrateRunVault(prepared: var PreparedRun; bundle: TopologyCliAnalysisBundle;
                      sourceRoot: string; fresh: bool = false) {.raises: [Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve the vault identity, freeze the intern snapshot, load kernel scope
  ## and hydrate the verified set — everything the frontier and the wave loop
  ## read on every iteration.
  ## Fresh mode: the verified set starts EMPTY. A certificate from a previous
  ## run may neither shrink the frontier nor satisfy a unit; every candidate is
  ## re-executed in this invocation.
  prepared.certDir = resolveCertificate(cvRuntimeCanonical)
  prepared.internSnapshot = buildInternSnapshot(bundle)
  let sourceCache = bundle.sourceContentCache
  prepared.contentResolver = buildCacheResolver(sourceCache)
  prepared.kernelScope = loadKernelScope(resolveScopeLockPath(), failClosed = true)
  let vaultHydrateStartMs = getMonoTime().ticks
  prepared.reuseContext = captureRunReuseContext(sourceRoot)
  try:
    let runCtxRes = captureWorkUnitRunContext(sourceRoot)
    if runCtxRes.isErr:
      logInfo("axiom_engine", "work-unit identity unavailable; vault reuse disabled: " &
        runCtxRes.error)
    else:
      let runCtx = runCtxRes.get()
      for node in bundle.analysis.state.nodes:
        if node.modulePath.len == 0:
          continue
        let idRes = captureWorkUnitIdentityForEntry(runCtx, node.modulePath)
        if idRes.isOk:
          prepared.workUnitIdentities[node.modulePath & "::" & node.functionName] =
            idRes.get()
  except CatchableError as e:
    prepared.workUnitIdentities.clear()
    logInfo("axiom_engine", "work-unit identity capture failed; vault reuse disabled: " & e.msg)
  if fresh:
    prepared.verifiedSet = initVerifiedSet(bundle.analysis.verificationQueue.len)
    prepared.preHydratedReuseRows = @[]
    logInfo("axiom_engine", "[fresh] vault verified-set hydration bypassed — frontier is the full scope")
  else:
    let hydrated = hydrateVerifiedSetWithRows(prepared.certDir,
      prepared.internSnapshot, bundle.analysis, prepared.contentResolver, prepared.kernelScope,
      expectedIdentities = prepared.workUnitIdentities,
      reuseContext = prepared.reuseContext)
    prepared.verifiedSet = hydrated.verified
    prepared.preHydratedReuseRows = hydrated.reuseRows
    if prepared.preHydratedReuseRows.len > 0:
      logInfo("axiom_engine", "vault-hydrate: " &
        $prepared.preHydratedReuseRows.len &
        " pre-frontier unit(s) carry reuse rows")
  logStage(skCertificate, "", "vault-hydrate completed", elapsedMs=int((getMonoTime().ticks - vaultHydrateStartMs) div 1_000_000))
  # I-F: capture universe digest at pipeline start for freshness guard.
  # Re-derive at closure-evaluation time; if they differ → closureComplete=false.
  prepared.universeDigestStart = sha256Hex(prepared.kernelScope.kernelSymbols.sorted(cmp).join("|"))

proc computeInitialFrontier(prepared: PreparedRun; bundle: TopologyCliAnalysisBundle;
                           computeLimit: int): seq[SorterNodeId] {.raises: [Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## The unverified frontier under the computed limit, for the given verified set.
  computeVerifiedFrontier(bundle.analysis, prepared.verifiedSet, prepared.internSnapshot,
    computeLimit, prepared.kernelScope, subjectMode = externalSubjectMode)

proc prepRegistryFlippedLanes(prepared: var PreparedRun; sourceRoot: string):
    tuple[ok: bool, failure: PrepareFailure]
    {.raises: [Exception], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Verify optional lane pins and payloads and require mandatory lane docs.
  ## Claim-only propositions documents never reach this proc (the engine skips
  ## lane preparation entirely for `isClaimOnlyIntake`); lane and mixed
  ## documents keep the full registry so an unrequested overlay adoption is
  ## refused fail-closed by the submission-authority guard
  ## (`submissionSelectionProblem`) instead of being silently filtered away.
  for entry in prepared.subjectRegistry.entries:
    let adapterOpt = capabilityAdapterFor(entry)
    if adapterOpt.isNone:
      continue
    let diag = flippedLaneDiagnostics(entry.specRelPath)
    if entry.presence == ppOptional and entry.governedBlobSha256.len > 0:
      let pin = verifySubjectBlobPin(entry.specRelPath, entry.governedModule,
        entry.governedBlobSha256, sourceRoot,
        entryPinWording(entry))
      if pin.isErr():
        return (false, documentRefusal(diag.pinRejected & pin.error))
      if not pin.get:
        logInfo("axiom_engine", diag.inertModule & entry.governedModule)
        continue
    let payloadRes = adapterOpt.get.validate(entry.raw)
    if payloadRes.isErr():
      return (false, documentRefusal(diag.docInvalid & payloadRes.error))
    prepared.registryPayloads.add((entry.specRelPath, payloadRes.get))
  # A flipped OPTIONAL lane whose DOCUMENT is absent has no entry to loop
  # exact line the retired legacy block logged. The check is per flipped
  # body-carry's two members flip in different PRs (sidecar PR-3, cout
  # PR-4), so a capability-level probe cannot stand in for either.
  for lanePath in flippedLaneSpecRelPaths:
    var present = false
    for entry in prepared.subjectRegistry.entries:
      if entry.specRelPath == lanePath:
        present = true
        break
    if not present:
      logInfo("axiom_engine", flippedLaneDiagnostics(lanePath).docAbsent)
  # documents' absence blocks the run fail-closed with the retired load
  # blocks' exact error lines. Never inert logs.
  block mandatoryPresenceChecks:
    for (lanePath, errPrefix, blockName) in [
        (base36RelationalRegistryEntryRelPath,
          "base36 sizing binding overlay unavailable (fail-closed): ",
          "sizing"),
        (base32RemRegistryEntryRelPath,
          "base32 rem binding overlay unavailable (fail-closed): ",
          "rem")]:
      var present = false
      for entry in prepared.subjectRegistry.entries:
        if entry.specRelPath == lanePath:
          present = true
          break
      if not present:
        let dirRes = resolveExternalSubjectSpecDir()
        if dirRes.isErr():
          return (false, documentRefusal(errPrefix & dirRes.error))
        return (false, documentRefusal(errPrefix &
          "cannot read spec overlay " & dirRes.get / lanePath &
          " (missing, unreadable, or not valid JSON)"))
  # coutMandatoryPresence check retained for exact backward compatibility
  block coutMandatoryPresence:
    var coutPresent = false
    for entry in prepared.subjectRegistry.entries:
      if entry.specRelPath == coutRegistryEntryRelPath:
        coutPresent = true
        break
    if not coutPresent:
      let coutDirRes = resolveExternalSubjectSpecDir()
      if coutDirRes.isErr():
        return (false, documentRefusal(
          "base36 C_out binding overlay unavailable (fail-closed): " &
          coutDirRes.error))
      return (false, documentRefusal(
        "base36 C_out binding overlay unavailable (fail-closed): " &
        "cannot read spec overlay " & coutDirRes.get /
        coutRegistryEntryRelPath &
        " (missing, unreadable, or not valid JSON)"))
  (true, PrepareFailure())

func projectRoutedCarrierIntoSelection*(prepared: var PreparedRun;
    modulePath, fnName: string) {.raises: [].} =
  ## Project a routed constructed-IR carrier into the run's selection and
  ## topology state (#1491). A constructed carrier has no subject-parse
  ## topology node, so target routing can pass on synthesis while the
  ## selection stays empty and the targeted wave carries zero requests and
  ## zero sorter work items. The synthetic node is dependency-free (the
  ## carrier is constructed IR with no callee edges) and the projection is
  ## idempotent.
  let nodeIdStr = modulePath & "::" & fnName
  var inFrontier = false
  for nid in prepared.frontier:
    if sorterNodeIdString(nid) == nodeIdStr:
      inFrontier = true
      break
  if not inFrontier:
    prepared.frontier.add(sorterNodeId(nodeIdStr))
  var inState = false
  for node in prepared.analysis.state.nodes:
    if sorterNodeIdString(node.id) == nodeIdStr:
      inState = true
      break
  if not inState:
    prepared.analysis.state.nodes.add(
      makeSorterNode(modulePath, fnName, sorterNodeId(nodeIdStr), @[]))

proc resolvePreparedTarget(prepared: var PreparedRun; task: ProofTask;
    subjectResolver: ModuleContentResolver; sourceRoot: string):
    tuple[ok: bool, failure: PrepareFailure]
    {.raises: [Exception], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Apply canonical and bare target-routing passes and refusal handling.
  var refusal = canonicalTargetRefusal(task.target, prepared.frontier.len)
  # the canonical pass first (attempted only on a canonical-target refusal,
  # exactly the retired arm's guard), then the bare pass below. The retired
  # arms' fail-closed asymmetry is reproduced verbatim: a canonical pass
  # failure LOGS and keeps the refusal; a bare pass failure ERRORS the run.
  if refusal.len > 0:
    # Canonical standalone targetability for a flipped lane's constructed
    # carriers (and governed symbols): same synthesizer, same census, same
    # clears the refusal; one that cannot keeps it (logged).
    for entry in prepared.subjectRegistry.entries:
      let adapterOpt = capabilityAdapterFor(entry)
      if adapterOpt.isNone:
        continue
      let payloadOpt = registryPayloadFor(prepared, entry.specRelPath)
      if payloadOpt.isNone:
        continue
      let routed = adapterOpt.get.routeTarget(payloadOpt.get, task.target)
      if routed.routed:
        let synth = adapterOpt.get.synthesize(routed.fnName, routed.modulePath,
          payloadOpt.get, subjectResolver, prepared.census, sourceRoot)
        if synth.isOk():
          # Display v3: record the routing winner's adopted overlay identity
          # for the routed unit (the decision dispatch already made).
          prepared.adoptedSpecRefs.add((routed.modulePath & "::" & routed.fnName,
            entry.specRelPath, entry.specId))
          if synth.value:
            projectRoutedCarrierIntoSelection(prepared, routed.modulePath,
              routed.fnName)
          refusal = ""
        else:
          logWarn("axiom_engine",
            flippedLaneDiagnostics(entry.specRelPath).carrierTarget &
            ": " & synth.error & " — canonical target refusal stands")
  if task.target.len > 0 and not task.target.contains("::") and
      prepared.frontier.len == 0:
    # A BARE carrier target names a constructed carrier that has NO
    # subject-parse presence at all: the canonical-target refusal machinery
    # the same synthesizer, the same census, the same carriers. A synthesis
    # failure is fail-closed (an explicitly requested carrier that cannot be
    # produced must never degrade into a silent empty run). Only a lane
    # whose routing accepts the bare name routes (routeTarget decides).
    for entry in prepared.subjectRegistry.entries:
      let adapterOpt = capabilityAdapterFor(entry)
      if adapterOpt.isNone:
        continue
      let payloadOpt = registryPayloadFor(prepared, entry.specRelPath)
      if payloadOpt.isNone:
        continue
      let routed = adapterOpt.get.routeTarget(payloadOpt.get, task.target)
      if routed.routed:
        let synth = adapterOpt.get.synthesize(routed.fnName, routed.modulePath,
          payloadOpt.get, subjectResolver, prepared.census, sourceRoot)
        if synth.isErr:
          return (false, documentRefusal(
            flippedLaneDiagnostics(entry.specRelPath).carrierTarget &
            " (fail-closed): " & synth.error))
        # Display v3: record the bare-routing winner's adopted overlay
        # identity for the routed unit (the decision dispatch already made).
        prepared.adoptedSpecRefs.add((routed.modulePath & "::" & routed.fnName,
          entry.specRelPath, entry.specId))
        if synth.value:
          projectRoutedCarrierIntoSelection(prepared, routed.modulePath,
            routed.fnName)
  if refusal.len > 0:
    if task.propositionIntake.propositions.len > 0:
      # BYOA 5.1: a propositions-introduced target whose lane is absent is
      # {LANE_NOT_EQUIPPED} rollup entry and the run completes in-contract
      # (exit 0/1). Non-propositions --target invocations keep the
      # fail-closed refusal unchanged (the WP4-e contract).
      logWarn("axiom_engine", refusal &
        " — propositions-introduced target: degrading to per-proposition " &
        "INCAPABLE{" & $pcrLaneNotEquipped & "} (byo_agent_proposition_contract §3); run continues")
    else:
      return (false, documentRefusal(refusal))
  (true, PrepareFailure())

proc checkFrontierEligibility(
    fnName, modulePath: string; prepared: var PreparedRun;
    subjectResolver: ModuleContentResolver; sourceRoot: string
): bool {.raises: [].} =
  ## Registry dispatch plus subject-source materialization eligibility.
  # Registry hit keeps the existing isFrontierSelectionEligible behavior;
  # a registry miss falls through to subject-source materialization.
  if isRegistryEligible(fnName):
    return true
  # capability's adapter decides, and the chain's return protocol is
  # preserved verbatim: ok(true) and ok(false) BOTH return; err falls
  # through to the examined symbol's own census record. Post-flip note
  # dispatch site): the iteration order stays load-bearing for the
  # governed stew/base36.nim::decodedLength symbol the body-carry members
  # the C_out carrier before the sizing composite (the retired arms sat
  # in exactly that order); bv (60) and d2 (50) are module-disjoint from
  # the base36 stew lanes.
  # An entry without a pre-validated payload is inert on this tree
  block registryDispatch:
    for entry in prepared.subjectRegistry.entries:
      let adapterOpt = capabilityAdapterFor(entry)
      if adapterOpt.isNone:
        continue
      let payloadOpt = registryPayloadFor(prepared, entry.specRelPath)
      if payloadOpt.isNone:
        continue
      if adapterOpt.get.declares(payloadOpt.get, fnName, modulePath):
        let synth = adapterOpt.get.synthesize(fnName, modulePath,
          payloadOpt.get, subjectResolver, prepared.census, sourceRoot)
        if synth.isOk():
          # Display v3: record the dispatch-winner lane's adopted overlay
          # identity for this unit (the decision dispatch already made).
          prepared.adoptedSpecRefs.add((modulePath & "::" & fnName,
            entry.specRelPath, entry.specId))
          return synth.value
        logWarn("axiom_engine",
          flippedLaneDiagnostics(entry.specRelPath).synthUnavailable &
          synth.error &
          " — examined symbol falls back to its own census record")
  classifyExternalCandidate(fnName, modulePath, subjectResolver, prepared.census,
    sourceRoot)

proc routeCarrierTargetIntoSelection(prepared: var PreparedRun; target: string;
    subjectResolver: ModuleContentResolver; sourceRoot: string):
    HashSet[string] {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Route a target that names no frontier node to a constructed carrier
  ## BEFORE frontier selection (#1744). A constructed carrier has no
  ## subject-parse topology node, so selection would otherwise log NotFound
  ## before `resolvePreparedTarget` synthesizes and projects it. Routing is
  ## adapter-driven (no lane/spec-id special case): each registry adapter
  ## decides whether the target routes; accepted synthesis projects the
  ## synthetic node into the frontier and topology state and returns the
  ## unit keys whose eligibility that accepted synthesis established.
  result = initHashSet[string]()
  if target.len == 0:
    return
  let indices = buildNodeIndices(prepared.analysis)
  var namesFrontierNode = false
  for nodeId in prepared.frontier:
    let nid = sorterNodeIdString(nodeId)
    if target.contains("::"):
      let colonPos = target.find("::")
      let targetModule = target[0 ..< colonPos]
      let targetFn = target[colonPos + 2 .. ^1]
      if indices.fnIdx.getOrDefault(nid, "") == targetFn and
          indices.moduleIdx.getOrDefault(nid, "") == targetModule:
        namesFrontierNode = true
        break
    elif nid.contains(target):
      namesFrontierNode = true
      break
  if namesFrontierNode:
    return
  for entry in prepared.subjectRegistry.entries:
    let adapterOpt = capabilityAdapterFor(entry)
    if adapterOpt.isNone:
      continue
    let payloadOpt = registryPayloadFor(prepared, entry.specRelPath)
    if payloadOpt.isNone:
      continue
    let routed = adapterOpt.get.routeTarget(payloadOpt.get, target)
    if not routed.routed:
      continue
    let synth = adapterOpt.get.synthesize(routed.fnName, routed.modulePath,
      payloadOpt.get, subjectResolver, prepared.census, sourceRoot)
    if synth.isErr():
      # Leave an unresolved route to resolvePreparedTarget's refusal path so
      # the existing fail-closed diagnostics and outcome stay authoritative.
      continue
    if synth.value:
      prepared.adoptedSpecRefs.add((routed.modulePath & "::" & routed.fnName,
        entry.specRelPath, entry.specId))
      projectRoutedCarrierIntoSelection(prepared, routed.modulePath,
        routed.fnName)
      result.incl(routed.modulePath & "::" & routed.fnName)
    break

proc selectPreparedFrontierImpl(prepared: var PreparedRun; target: string;
    subjectResolver: ModuleContentResolver; sourceRoot: string;
    frontierLimit: int): tuple[preSelectLen, postSelectLen: int]
    {.raises: [], axiomEffect: IOEffect,
      tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## #1744 frontier selection phase: project an accepted routed carrier
  ## target into the frontier/topology state BEFORE selection so the
  ## carrier-name target form produces the same single-match selection
  ## verdict as the governed-symbol target form (and no premature NotFound
  ## diagnostic). Returns the pre/post-selection lengths for the summary log.
  prepared.census = ExternalCandidateCensus()
  let routedCarrierUnits = routeCarrierTargetIntoSelection(prepared, target,
    subjectResolver, sourceRoot)
  prepared.preEligibilityFrontier = prepared.frontier
  let nodeIndices = buildNodeIndices(prepared.analysis)
  var local = prepared
  let isEligible = proc(fnName, modulePath: string): bool {.raises: [].} =
    if (modulePath & "::" & fnName) in routedCarrierUnits:
      return true
    checkFrontierEligibility(fnName, modulePath, local, subjectResolver,
      sourceRoot)
  result.preSelectLen = local.frontier.len
  local.frontier = selectFrontierNodes(local.preEligibilityFrontier,
    target, nodeIndices.fnIdx, nodeIndices.moduleIdx, frontierLimit,
    isEligible)
  result.postSelectLen = local.frontier.len
  prepared = local

template selectPreparedFrontier*(prepared: var PreparedRun; target: string;
    subjectResolver: ModuleContentResolver; sourceRoot: string;
    frontierLimit: int): untyped =
  selectPreparedFrontierImpl(prepared, target, subjectResolver, sourceRoot,
    frontierLimit)

func attachPreHydratedEligibility(prepared: var PreparedRun) {.raises: [].} =
  ## Admit verified pre-hydrated reuse rows as proof candidates.
  if prepared.preHydratedReuseRows.len > 0:
    var eligibilityObj = prepared.reportJson{"eligibility"}
    if eligibilityObj.isNil or eligibilityObj.kind != JObject:
      eligibilityObj = newJObject()
      prepared.reportJson["eligibility"] = eligibilityObj
    for row in prepared.preHydratedReuseRows:
      # Fail-closed: only a verified cache hit whose complete reuse record was
      # measured under THIS run's context may be admitted as a required proof
      # candidate. A row with any missing/mismatched basis stays unclassified
      # (never admitted on speculation).
      if not hasVerifiedReuseBasis(row):
        continue
      if row.reuseRecord.executionBundleFingerprint !=
          prepared.reuseContext.executionBundleFingerprint or
          row.reuseRecord.executionConfigDigest !=
            prepared.reuseContext.executionConfigDigest or
          row.reuseRecord.toolchainIdentity != prepared.reuseContext.toolchainIdentity or
          row.reuseRecord.validatedAtEpoch != prepared.reuseContext.currentEpoch:
        continue
      let unitId = sorterNodeIdString(row.nodeId)
      if unitId.len > 0 and not eligibilityObj.hasKey(unitId):
        eligibilityObj[unitId] = %"elProofCandidate"

func attachClaimAccountingEligibility(prepared: var PreparedRun) {.raises: [].} =
  ## Admit each claim-path accounting unit (`claim:<propositionId>`) into the
  ## eligibility map as `ogrGenerated` (REQUIRED) so the canonical OGR plan
  ## input, runAccounting reducer and VDA all see the same claim unit universe.
  ## Only actual evaluated claim outputs are admitted; malformed/unadmitted
  ## claim propositions stay INCAPABLE with zero accounting units.
  let intake = prepared.propositionIntake
  if intake.claimOutputs.len == 0:
    return
  var eligibilityObj = prepared.reportJson{"eligibility"}
  if eligibilityObj.isNil or eligibilityObj.kind != JObject:
    eligibilityObj = newJObject()
    prepared.reportJson["eligibility"] = eligibilityObj
  for i, co in intake.claimOutputs:
    let uid = claimOutputUnitId(co, i)
    if uid.len > 0 and not eligibilityObj.hasKey(uid):
      eligibilityObj[uid] = %"ogrGenerated"

func claimOutputsNodeOf(intake: PropositionIntake): JsonNode {.raises: [].} =
  ## Deterministic `claimOutputs` JSON array for persistence/VDA, or nil when
  ## the intake evaluated no claim-form v2 proposition.
  if intake.claimOutputs.len == 0: return nil
  result = newJArray()
  for item in intake.claimOutputs:
    result.add(item)

proc prepareProofRun(task: ProofTask; sourceRoot: string;
                     shortcutStatePathOverride: string): Result[PreparedRun, PrepareFailure] {.
  raises: [Exception], axiomEffect: IOEffect,
  tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Topology scan -> vault hydration -> frontier selection -> pre-loop persist.
  ## Everything the wave loop needs, resolved before any wave runs.
  var prepared: PreparedRun
  prepared.fresh = task.fresh
  # -- VS-2 PR-6: external-subject registry - the AUTHORITATIVE load (section 2.3) --
  # All six lanes flipped (PR-1..PR-6): the registry is loaded ONCE per run,
  # here. The legacy chain arms (sizing, rem) were retired in PR-6; the
  # parity shadow is gone. A load rejection (any document) blocks the run
  # fail-closed.
  # BYOA specDir seam: the runtime proposition overlay ($AXIOM_STATE_DIR/specs,
  # installed by the --proposals intake) shadow-merges over the committed
  # catalog when present - same specRelPath wins by the overlay document;
  # envelope + duplicate-specId + overlap checks stay fail-closed unchanged.
  let subjectRegistryRes = loadExternalSubjectRegistry(
    overlayDir = runtimeOverlaySpecDir())
  if subjectRegistryRes.isErr():
    return err(documentRefusal(
      "external subject registry unavailable (fail-closed): " &
      subjectRegistryRes.error))
  prepared.subjectRegistry = subjectRegistryRes.get
  prepared.propositionIntake = task.propositionIntake
  # Claim-form-only propositions are evaluated purely through the claim path:
  # no lane registry payload preparation/dispatch/carrier synthesis, no target
  # routing, no frontier selection and no pre-frontier vault reuse hydration.
  # A claim target that happens to match a governed lane symbol therefore
  # cannot silently adopt that lane or emit foreign lane units/display blocks.
  let claimOnly = isClaimOnlyIntake(task.propositionIntake)
  # Flipped-lane presence + pin + payload (section 2.3 rule 3, section 2.4): an entry with
  # an installed adapter is pin-verified against this run's subject root,
  # then payload-validated from ITS OWN raw document (no second semantic
  # source). Absent module under the root -> explicitly-logged inert binding;
  # present-but-invalid -> fail-closed regardless of presence policy. The
  # sidecar entry's pin carries the adoption-record mismatch wording - the
  # diagnostic voice its retired lane body logged (section 2.4). The C_out entry
  # runs NO pin (mandatory lanes never had one) and its payload validation
  # carries the same fail-closed voice the retired load block logged.
  # Generic subject-intake validation against the ACTUAL subject source:
  # an unmarked non-routine governed symbol (e.g. a template) fails intake
  # naming its declaration kind (UNSUPPORTED_SUBJECT_SYMBOL_KIND). Marked
  # constructed-only entries are verified against their declared kinds.
  let intakeRes = validateSubjectIntakeAgainstSource(
    prepared.subjectRegistry.entries, sourceRoot)
  if intakeRes.isErr():
    return err(documentRefusal(intakeRes.error))
  # Claim-only intake skips lane preparation entirely (above). Lane and mixed
  # documents keep the full registry preparation: unrequested overlay adoption
  # is refused fail-closed by the submission-authority guard below
  # (submissionSelectionProblem -> SUBMITTED_SPEC_NOT_ADOPTED), never silently
  # filtered into a different dispatch outcome.
  if not claimOnly:
    let registryPrep = prepRegistryFlippedLanes(prepared, sourceRoot)
    if not registryPrep.ok:
      return err(registryPrep.failure)
  let effectiveQueueLimit = task.limit.resolve()
  let analysisRes = analyzeSubjectSource(sourceRoot, effectiveQueueLimit, not task.limit.isUnlimited())
  if analysisRes.isErr(): return err(internalFailure(analysisRes.error))
  let bundle = analysisRes.get()
  prepared.analysis = bundle.analysis
  prepared.sourceRoot = bundle.sourceRoot

  # Build VerifiedSet from the certificate vault and compute the unverified frontier.
  # Vault resolves to the RUNTIME canonical store (data/trusted/certificates/)
  # for reading - the current-product-truth source. Reference/engineering readers
  # (src/verification/certificates/) are separate and used only by maintenance tools.
  # Claim-only runs force the empty/fresh hydration so no pre-hydrated lane row
  # can enter accounting beside the claim units.
  hydrateRunVault(prepared, bundle, sourceRoot, fresh = task.fresh or claimOnly)
  let frontierLimit = if task.limit.isUnlimited(): 0 else: effectiveQueueLimit
  if claimOnly:
    prepared.computeLimit = 0
    prepared.frontier = @[]
    prepared.preEligibilityFrontier = @[]
    prepared.census = ExternalCandidateCensus()
  else:
    let subjectResolver = makeSubjectResolver(sourceRoot, bundle.sourceContentCache)
    # F1: when an explicit --target is present, compute the UNRESTRICTED frontier so
    # target pre-filtering can find the symbol even when it lies beyond the --limit
    # boundary. selectFrontierNodes re-applies frontierLimit in its Step 3, so the
    # effective limit is preserved for the selected prepared. No-target runs keep the
    # original bounded computation (zero-drift).
    prepared.computeLimit = if task.target.len > 0: 0 else: frontierLimit
    prepared.frontier = computeInitialFrontier(prepared, bundle, prepared.computeLimit)
    if prepared.frontier.len == 0 and effectiveQueueLimit > 0:
      logInfo("axiom_engine", "NO_ADMISSIBLE_VKD_CANDIDATE: no admissible kernel-scope candidate available (kernelScope.kernelSymbols.len=" &
        $prepared.kernelScope.kernelSymbols.len & ")")

    # #1744: project an accepted routed constructed-carrier target into the
    # frontier/topology state BEFORE frontier selection, so the carrier-name
    # target form produces the same single-match selection verdict as the
    # governed-symbol target form (no premature frontier_selection NotFound).
    # The selection phase snapshots the pre-eligibility frontier, builds the
    # node indices, and applies --target filter + eligibility gate + limit in
    # the correct order (target before automatic filtering; eligibility remains
    # a final guard). The candidacy census is initialized inside the phase and
    # populated only on the registry-MISS branch (external subjects only).
    let selection = selectPreparedFrontier(prepared, task.target, subjectResolver,
      sourceRoot, frontierLimit)
    let preSelectLen = selection.preSelectLen
    let postSelectLen = selection.postSelectLen

    let targetResolution = resolvePreparedTarget(prepared, task, subjectResolver, sourceRoot)
    if not targetResolution.ok:
      return err(targetResolution.failure)

    logSelectionSummary(task.target, prepared.preEligibilityFrontier, preSelectLen, postSelectLen)

  # Submission authority (fail-closed): every dispatch adoption must be the
  # submitted spec (specId exact match AND canonical content digest bound to
  # the intake-frozen overlay digest). A dispatch winner the submitter did not
  # name refuses the run here, before any wave runs or any certificate is
  # minted (SUBMITTED_SPEC_NOT_ADOPTED / SUBMITTED_SPEC_DIGEST_MISMATCH).
  var adoptedChoices: seq[AdoptedSpecChoice] = @[]
  for adopted in prepared.adoptedSpecRefs:
    var digest = ""
    for entry in prepared.subjectRegistry.entries:
      if entry.specRelPath == adopted.specRelPath:
        digest = entry.specDigest
        break
    adoptedChoices.add(AdoptedSpecChoice(unitKey: adopted.unitKey,
      specRelPath: adopted.specRelPath, specId: adopted.specId,
      specDigest: digest))
  let selectionProblem = submissionSelectionProblem(prepared.propositionIntake,
    adoptedChoices, prepared.subjectRegistry.entries)
  if selectionProblem.len > 0:
    return err(documentRefusal(selectionProblem))
  prepared.specSelections = frozenSpecSelections(prepared.propositionIntake,
    adoptedChoices)

  # §13.1 frozen scope policy: record what the eligibility gate excluded at
  # start and freeze the declared required set. Later-wave frontier
  # recomputation filters through excludedUnits — a unit the gate excluded at
  # start never re-enters a later wave (execution_accounting_contract.md §13.1).
  var selectedSet = initHashSet[string]()
  for nid in prepared.frontier.items:
    let nidStr = sorterNodeIdString(nid)
    selectedSet.incl(nidStr)
    prepared.declaredRequired.add(nidStr)
  prepared.declaredRequired.sort()
  for nid in prepared.preEligibilityFrontier.items:
    let nidStr = sorterNodeIdString(nid)
    if nidStr notin selectedSet:
      prepared.excludedUnits.incl(nidStr)
  # §13.1 start-snapshot unification: VKD baseline and the IR selection basis
  # are read once here; phase-10 and the wave loop consume the frozen values.
  prepared.targetVkd = readBaselineVkdFixed4(block:
    let sr = getEnv("AXIOM_STATE_DIR", "").strip()
    if sr.len > 0: sr / BaselineDataDir / BaselineFileName
    else: getCurrentDir() / BaselineDataDir / BaselineFileName)
  prepared.verifiedFuncsInitial = collectVerifiedFuncNames(prepared.verifiedSet,
    prepared.internSnapshot, bundle.analysis.state.nodes)

  # ── Execution-authority runtime prerequisite preflight (#1746) ───────────
  # The frozen execution intent is known here, BEFORE any wave/replay runs: a
  # selected/eligible carrier that stamps a replay harness template
  # (SubjectParseBoundComponents.replayHarnessTemplate, populated at the
  # registry-driven synthesis sites in this file) makes the replay harness
  # toolchain applicable to THIS run. The runtime contract manifest is the sole
  # authority for the required component/version; the intent lane(s) come from
  # the manifest's own requiredFor graph (replayIntentLanes, never a hardcoded
  # lane id or spec id) and the probe is measured now. A missing or
  # wrong-version prerequisite fails closed (INVALID_INPUT, exit 3) naming the
  # component and its expected version, instead of degrading later to a silent
  # rvUnavailable replay. Non-replay runs derive no intent lane and are
  # unaffected (replay-only components report NOT_APPLICABLE).
  var hasStampedReplay = false
  for candidate in prepared.census.eligible:
    if candidate.parseBound.replayHarnessTemplate.len > 0:
      hasStampedReplay = true
      break
  if hasStampedReplay:
    let preflightRootRes = findRepoRootStrict()
    if preflightRootRes.isErr():
      return err(documentRefusal(
        "RUNTIME_PREFLIGHT_UNAVAILABLE: Axiom root unresolved (fail-closed): " &
        preflightRootRes.error))
    let preflightRes = buildPreflightDocumentForRun(
      preflightRootRes.get(), hasStampedReplay)
    if preflightRes.isErr():
      return err(documentRefusal(
        "RUNTIME_PREFLIGHT_UNAVAILABLE: " & preflightRes.error))
    let preflightDoc = preflightRes.get()
    let intentBlocked = intentPreflightBlockedReason(preflightDoc)
    if intentBlocked.len > 0:
      return err(documentRefusal(
        "RUNTIME_PREFLIGHT_NOT_READY: " & intentBlocked))
    var intentLaneList: seq[string] = @[]
    for lane in preflightDoc{"intentLanes"}:
      intentLaneList.add(lane.getStr(""))
    logInfo("axiom_engine",
      "runtime preflight: READY for execution intent lane(s) [" &
      intentLaneList.join(", ") & "] (stamped replay carrier selected)")

  let ranked = loadRankedSelectionState()
  (prepared.selState, prepared.cacheDir) = (ranked.state, ranked.cacheDir)
  rankBySelectionScore(prepared.frontier, prepared.selState)

  # Adaptive budget: scale with frontier size × MaxGasCostPerNode
  prepared.engine = initAxiomEngine(getMonoTime().ticks)
  prepared.reportJson = buildPreLoopReport(bundle, prepared.frontier, prepared.census)
  # workunit_fingerprint_cas_contract §2.5 Phase 1b (#697): pre-frontier hydration rows are observed
  # units. Classify each as a proof candidate where no classification exists so
  # the canonical OGR required set accounts it (never override the census
  # classification). Without this the unit would be UNRESOLVED and a warm run
  # could never project PASS(REUSED) — the exact silent exclusion this phase
  # closes.
  attachPreHydratedEligibility(prepared)
  attachClaimAccountingEligibility(prepared)
  # §13.1: the pre-run snapshot document carries the declared set.
  prepared.reportJson["declaredRequired"] = %prepared.declaredRequired
  prepared.preRun = buildPreRunContext(prepared.reportJson)
  prepared.statePath = resolveAxStatePath(shortcutStatePathOverride)
  let persisted = persistAxProofState(prepared.statePath, prepared.reportJson)
  if persisted.isErr(): return err(internalFailure(persisted.error))
  ok(prepared)

func claimPropositionRollup(intake: PropositionIntake;
    p: PropositionInput): Option[PropositionRollupDisplay] {.raises: [].} =
  ## Structured claim IR v2 rollup entry: the intake-evaluated claim output
  ## carries the claim-authority outcome and model completeness; the display
  ## layer only projects the verdict. None when no claim output exists for the
  ## proposition (the caller then keeps the fail-closed INCAPABLE entry).
  for co in intake.claimOutputs:
    if co.getOrDefault("id").getStr("") == p.id:
      return some(PropositionRollupDisplay(
        id: p.id,
        capabilityStatus: propositionCapabilityCapableSpelling,
        capabilityReason: "",
        attempted: true,
        verdict: claimRollupVerdictOf(co)))
  none(PropositionRollupDisplay)

proc resolveSubjectProvenanceNodes(intake: PropositionIntake; sourceRoot: string;
    runSubject: JsonNode; specSelections: seq[SelectedSpec] = @[]):
    Result[tuple[subjectBindingNode, proposalsNode: JsonNode], string] {.
    raises: [Exception, IOEffect], axiomEffect: IOEffect,
    tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## P1/P2 provenance records (docs/spec/ci_result_contract.md). Execution-bound:
  ## the intake record already carries the measured identity; the runSubject
  ## measured at pipeline start must agree with it (a checkout moved between
  ## binding and execution fails closed). Static proposals: declared claim
  ## preserved, measured commit/tree recorded from runSubject best-effort
  ## (claims are NOT compared in static).
  var subjectBindingNode: JsonNode = intake.subjectBinding
  if intake.subjectBindingMode == sbmExecutionBound:
    if runSubject.isNil or runSubject.kind != JObject:
      return err("SUBJECT_MISMATCH: execution-bound run has no measured run subject (fail-closed)")
    if runSubject{"commit"}.getStr("") != subjectBindingNode{"measured"}{"commit"}.getStr("") or
        runSubject{"tree"}.getStr("") != subjectBindingNode{"measured"}{"tree"}.getStr(""):
      return err("SUBJECT_MISMATCH: checkout identity differs between execution-bound intake and run (fail-closed)")
  elif intake.propositions.len > 0:
    var measuredRepo = ""
    var measuredCommit = ""
    var measuredTree = ""
    if not runSubject.isNil and runSubject.kind == JObject:
      measuredCommit = runSubject{"commit"}.getStr("")
      measuredTree = runSubject{"tree"}.getStr("")
    let repoProbe = captureRunSubjectRepository(sourceRoot)
    if repoProbe.isOk:
      measuredRepo = repoProbe.get
    var relation = "unmeasured"
    if measuredCommit.len == 40:
      relation = if measuredCommit == intake.subjectCommit.toLowerAscii(): "exact" else: "different"
    subjectBindingNode = subjectBindingJson(sbmStatic, intake.subjectRepository,
      intake.subjectCommit, measuredRepo, measuredCommit, measuredTree,
      relation, enforcement = false)
  let proposalsNode =
    if intake.propositions.len > 0:
      proposalsMetaJson(intake.documentSha256, intake.agentId, intake.agentVersion,
        intake.subjectRepository, intake.subjectCommit, intake.target,
        intake.propositions, intake.overlaySpecRelPaths,
        intake.overlaySpecSelections, specSelections)
    else: nil
  ok((subjectBindingNode, proposalsNode))

proc appendDisplayAndPersist(prepared: PreparedRun; proofReport: var ProofReport;
    runResult: CanonicalRunResult; waves: WaveOutcome; projections: JsonNode;
    sourceRoot: string; runSubject: JsonNode = nil): Result[string, string] {.
    raises: [Exception, IOEffect], axiomEffect: IOEffect,
    tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Display v3 projection + state-file persist: the display iterates the
  ## run's unit-evidence keys and resolves each unit's adopted overlay
  ## identity from `prepared.adoptedSpecRefs` (the dispatch-winner record —
  ## no priority recomputation, no hardwired lane document); a key without a
  ## binding is an ungoverned unit → no block (same as the retired C_out
  ## resolution produced). The subject probe runs ONCE PER GOVERNING ENTRY
  ## (≤ registry size), never per unit. Any scope binding unmet ⇒ that
  ## unit's block is absent, never fabricated; a persist failure is
  ## fail-closed. The same loop assembles the WP-B `findingEvidence`
  ## carrier — the governed units' machine observations + verbatim quartet
  ## payload lines + subject probe identity, persisted at the state document
  ## ROOT (fixed reporter-consumed interface). A scope-unmet unit still
  ## persists its evidence there — evidence is not display; an ungoverned
  ## unit (no resolving adoptedSpecRef → no probe) is in neither.
  var unitBlocks: seq[JsonNode] = @[]
  var findingEvidence = newJObject()
  var entryProbes: seq[tuple[specRelPath: string;
      probe: BugVerdictSubjectIdentity]] = @[]
  block displayProjection:
    for unitKey in keys(waves.unitEvidence):
      let adopted = adoptedSpecRefFor(prepared, unitKey)
      if adopted.isNone:
        continue  # ungoverned unit — no block (never fabricated)
      let specRelPath = adopted.get.specRelPath
      let rawOpt = registryEntryRawFor(prepared, specRelPath)
      if rawOpt.isNone:
        continue  # fail-soft: the entry is absent — the display never fabricates
      var probe: BugVerdictSubjectIdentity
      var probed = false
      for p in entryProbes:
        if p.specRelPath == specRelPath:
          probe = p.probe
          probed = true
          break
      if not probed:
        # ONE probe per governing entry, reused by every unit it governs.
        probe = probeSubjectIdentity(sourceRoot, rawOpt.get)
        entryProbes.add((specRelPath, probe))
      # WP-B evidence carrier — collectUnitQuartet is the SAME producer the
      # display builder consumes (a deterministic pure traversal over the
      # same inputs: same values, no second authority); machineEstablishedOf
      # is the shared §2.4d conjunction. Field spellings are the fixed
      # reporter interface — do not rename.
      let unitLeg = collectUnitQuartet(runResult, waves.unitEvidence, unitKey)
      findingEvidence[unitKey] = %*{
        "claimOutcome": unitLeg.claimOutcome,
        "rowStatus": unitLeg.rowStatus,
        "machineVerdict": $runResult.runOutcome.verdict,
        "machineEstablished": machineEstablishedOf(unitLeg),
        "counterExample": unitLeg.quartetLines,
        "quartetPayloadDigest": unitLeg.quartetPayloadDigest,
        "subjectCommit": probe.commit,
        "subjectBlob": probe.blob}
      let unitBlock = buildBugVerdictDisplayJson(runResult, waves.unitEvidence,
        probe, rawOpt.get, specRelPath, adopted.get.specId, unitKey)
      if not unitBlock.isNil:
        unitBlocks.add(unitBlock)
  var propositionRollup: seq[PropositionRollupDisplay] = @[]
  let intake = prepared.propositionIntake
  if intake.propositions.len > 0:
    for p in intake.propositions:
      var seedReason = none(PropositionCapabilityReason)
      for seed in intake.incapableSeeds:
        if seed.id == p.id:
          seedReason = some(seed.reason)
          break
      if seedReason.isSome:
        # Intake-decided capability fact — the display layer only projects
        # it; no lane attempt, no verdict (never fabricated).
        propositionRollup.add(PropositionRollupDisplay(
          id: p.id,
          capabilityStatus: propositionCapabilityIncapableSpelling,
          capabilityReason: $seedReason.get,
          capabilityDetail: incapableDetail(intake, p.id),
          attempted: false,
          verdict: ""))
        continue
      if p.form == pfClaim:
        # Structured claim IR v2 (claim lane): the display layer only projects
        # the intake-evaluated claim output (fail-closed INCAPABLE if absent).
        let claimRollup = claimPropositionRollup(intake, p)
        if claimRollup.isSome:
          propositionRollup.add(claimRollup.get)
        else:
          propositionRollup.add(PropositionRollupDisplay(
            id: p.id,
            capabilityStatus: propositionCapabilityIncapableSpelling,
            capabilityReason: $pcrClaimLaneNotEquipped,
            attempted: false,
            verdict: ""))
        continue
      # Catalog-resolvable lane-form proposition: the frozen selection record
      # (SelectedSpec, built at prepare from the authorized dispatch adoption)
      # is the single consumed source deciding LANE_NOT_EQUIPPED vs attempted.
      # A submitted spec whose dispatch adoption did not happen (superseded by
      # another explicitly submitted spec's precedence) stays INCAPABLE; an
      # unauthorized adoption never reaches this point (prepare failed closed).
      let selected = selectionForSubmittedSpec(prepared.specSelections, p.specId)
      if selected.isNone:
        propositionRollup.add(PropositionRollupDisplay(
          id: p.id,
          capabilityStatus: propositionCapabilityIncapableSpelling,
          capabilityReason: $pcrLaneNotEquipped,
          attempted: false,
          verdict: ""))
        continue
      let selection = selected.get
      # Attempted: the verdict projects from the SAME inputs the unit block
      # consumed (collectUnitQuartet + the run verdict) via the exported
      # propositionVerdictOf — no second decision path. The 4th conjunct is
      # the unit's serialized §2.1 vdVerified observation (DEBT#531).
      let unitLeg = collectUnitQuartet(runResult, waves.unitEvidence,
        selection.unitKey)
      propositionRollup.add(PropositionRollupDisplay(
        id: p.id,
        capabilityStatus: propositionCapabilityCapableSpelling,
        capabilityReason: "",
        attempted: true,
        verdict: propositionVerdictOf(unitLeg.claimOutcome,
          $runResult.runOutcome.verdict, unitLeg.quartetComplete,
          unitLeg.verificationDecision)))
  let displayContainer = if unitBlocks.len > 0 or propositionRollup.len > 0:
    displayContainerJson(unitBlocks, propositionRollup)
  else:
    nil
  if not displayContainer.isNil:
    prepared.reportJson["display"] = displayContainer
  var claimOutputsNode: JsonNode = nil
  if intake.claimOutputs.len > 0:
    claimOutputsNode = newJArray()
    for item in intake.claimOutputs:
      claimOutputsNode.add(item)
  if not claimOutputsNode.isNil:
    prepared.reportJson["claimOutputs"] = claimOutputsNode
  proofReport.outputJson = renderJsonMultiline(prepared.reportJson)
  proofReport.canonicalRunResult = runResult
  let freshnessMarker = %*{
    "contract": "axiom.fresh-prove.v1",
    "fresh": prepared.fresh,
    "reuseBypass": (if prepared.fresh:
      %*["vault-verified-set", "vault-spec-priming",
          "certificate-hydration", "summary-cache"]
    else:
      newJArray()),
    "authoritative": false}
  let provenanceRes = resolveSubjectProvenanceNodes(intake, sourceRoot, runSubject,
    prepared.specSelections)
  if provenanceRes.isErr():
    return err(provenanceRes.error)
  let persisted = renderPersist(prepared.statePath, runResult, prepared.preRun,
    projections, displayContainer,
    (if findingEvidence.len > 0: findingEvidence else: nil),
    freshnessMarker,
    waves.unitEvidence, runSubject, claimOutputsNode,
    provenanceRes.get.subjectBindingNode, provenanceRes.get.proposalsNode)
  if persisted.isErr():
    return err(persisted.error)
  ok(persisted.get)

proc canonicalProofExitCode(priorExit: int; reportJson: JsonNode): int {.
    raises: [Exception, IOEffect], axiomEffect: IOEffect,
    tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect],
    axiomDecision(id = "DECISION-0832", reason = "Canonical prove exit projection: a persist failure (INTERNAL_ERROR=2) stays an I/O outcome, every other exit is reprojected from the finalized canonical report's runOutcome.verdict through the single adapter. Environment levers are read once at this I/O boundary and can only demote", adr = "docs/adr/0001-fail-closed-result-type.md", introduced = "v34").} =
  if priorExit == CliOutcome.INTERNAL_ERROR.exitCode():
    return priorExit
  axProofShortcutExitCode(reportJson,
    requirePerfectAsi = getAxiomEnv(evRequirePerfectAsi) == "1",
    continueOnError = getAxiomEnv(evContinueOnError) == "1")

proc resolveRunSubject(repoRoot: string): JsonNode {.
    raises: [Exception, IOEffect], axiomEffect: IOEffect,
    tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  let res = captureRunSubject(repoRoot)
  if res.isErr:
    logInfo("axiom_engine", "run subject unavailable; report will read UNBOUND: " &
      res.error)
  if res.isOk: res.get else: nil

proc runProofPipeline*(
  task: ProofTask;
  cwdOverride: string;
  shortcutStatePathOverride: string;
  planPath: string = ""
): Result[ProofReport, PrepareFailure] {.raises: [Exception, IOEffect], axiomEffect: IOEffect, tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Topology scan → adaptive budget calculation → batch UAP pipeline.
  ## Refusals keep their class across the boundary: prepare-phase document
  ## refusals stay INVALID_INPUT; wave/engine failures become INTERNAL_ERROR.
  let sourceRoot = if cwdOverride.len > 0: cwdOverride else: getCurrentDir()
  let runSubject = resolveRunSubject(sourceRoot)
  if task.propositionIntake.subjectBindingMode == sbmExecutionBound:
    let bound = task.propositionIntake.subjectBinding
    if runSubject.isNil or bound.isNil or
        runSubject{"commit"}.getStr("") != bound{"measured"}{"commit"}.getStr("") or
        runSubject{"tree"}.getStr("") != bound{"measured"}{"tree"}.getStr(""):
      return err(documentRefusal(
        "SUBJECT_MISMATCH: execution-bound subject identity not measurable or changed before proof pipeline (fail-closed)"))
  let prepareStartMs = getMonoTime().ticks
  let preparedRes = prepareProofRun(task, sourceRoot, shortcutStatePathOverride)
  if preparedRes.isErr():
    return err(preparedRes.error)
  logStage(skCliEntry, "", "prepare completed", elapsedMs=int((getMonoTime().ticks - prepareStartMs) div 1_000_000))
  var prepared = preparedRes.get()
  var verifiedSet = prepared.verifiedSet; var frontier = prepared.frontier

  let waveInputs = makeWaveInputs(prepared, task, planPath)
  let wavesStartMs = getMonoTime().ticks
  let waves = runVerificationWaves(waveInputs, prepared.engine, frontier, verifiedSet)
  if not waves.ok:
    return err(internalFailure(waves.errMsg))
  logStage(skSwat, "", "waves completed", elapsedMs=int((getMonoTime().ticks - wavesStartMs) div 1_000_000))
  var proofReport = waves.report
  verifiedSet = waves.verifiedSet
  frontier = waves.frontier

  # ── CLOSURE EVALUATION (post-wave) — recomputed from MERGED rows +
  # cumulative verifiedSet (X1 canonical boundary; closure_evaluation.nim
  # signature unchanged — the merged nodeReports are passed in). ──
  # §13.1 I-F disk re-derivation: digestEnd comes from a fresh fail-closed
  # disk read of the scope lock — a digest re-derived from the in-memory
  # snapshot would never see a mid-run scope change, which is exactly what
  # the freshness guard exists to catch.
  let scopeEndDisk = loadKernelScope(resolveScopeLockPath(), failClosed = true)
  let closureJson = evaluateClosure(prepared.analysis, prepared.kernelScope, verifiedSet,
    waves.mergedNodeReports, frontier, waves.wavesExecuted,
    prepared.universeDigestStart, prepared.internSnapshot,
    sha256Hex(scopeEndDisk.kernelSymbols.sorted(cmp).join("|")))

  # ── POST-LOOP: crossValidation, canonical aggregation, projections, persist, ASI ──
  var crossValidationJson: JsonNode = runCrossValidation(waves.mergedRequestCount)

  let leanVerifyRes = resolveLeanVerifyJson()
  if leanVerifyRes.isErr():
    return err(internalFailure(leanVerifyRes.error))
  let leanVerifyJson = leanVerifyRes.get()

  # The governed evidence carrier keys — the exact set appendDisplayAndPersist
  # projects into findingEvidence (adopted spec entry + resolvable registry
  # raw). Passed to VDA's evidence-established gate so the execution decision
  # and the restored-state read decision evaluate the same carrier.
  var governedEvidenceKeys: seq[string] = @[]
  for unitKey in keys(waves.unitEvidence):
    let adopted = adoptedSpecRefFor(prepared, unitKey)
    if adopted.isNone:
      continue
    if registryEntryRawFor(prepared, adopted.get.specRelPath).isNone:
      continue
    governedEvidenceKeys.add(unitKey)
  governedEvidenceKeys.sort()
  let claimOutputsNode = claimOutputsNodeOf(prepared.propositionIntake)
  let runResult = buildCanonicalRunOutcome(prepared.reportJson{"eligibility"},
    prepared.reportJson{"census"}, waves, prepared.universeDigestStart,
    reuseContext = prepared.reuseContext, subjectBound = not runSubject.isNil,
    governedEvidenceKeys = governedEvidenceKeys, claimOutputs = claimOutputsNode)

  let projections = buildPostLoopProjections(closureJson, crossValidationJson, leanVerifyJson,
    %*{"irPipelineFailures": waves.irPipelineFailures,
       "discoveredBeyond": waves.discoveredBeyond})

  # renderLegacyReport — PURE projection of the full legacy report from
  # (CanonicalRunResult, PreRunContext, projections).
  prepared.reportJson = renderLegacyReport(runResult, prepared.preRun, projections)
  # T3 display + persist — the §2.8 registry-raw projection and the state
  # file write, one cohesive tail (see appendDisplayAndPersist).
  let persistStartMs = getMonoTime().ticks
  let repersisted = appendDisplayAndPersist(prepared, proofReport, runResult,
    waves, projections, sourceRoot, runSubject)
  if repersisted.isErr():
    return err(internalFailure(repersisted.error))

  if not task.attemptCapture.isNil:
    proofReport.selectedUnits = prepared.declaredRequired
    proofReport.selectedScopeDigest = attemptScopeDigest(prepared.kernelScope)
    if proofReport.selectedScopeDigest != attemptScopeDigest(scopeEndDisk):
      return err(internalFailure("selected attempt scope changed during proof"))
    proofReport.runSubject = runSubject
  recordSelectionOutcome(prepared.selState, prepared.cacheDir, prepared.reportJson, frontier)
  logStage(skReport, "", "persist completed", elapsedMs=int((getMonoTime().ticks - persistStartMs) div 1_000_000))
  ok(proofReport)

proc runProofPipelineWithExit(task: ProofTask; cwdOverride: string;
    shortcutStatePathOverride: string; planPath = ""): Result[ProofReport, PrepareFailure] {.
    raises: [Exception, IOEffect], axiomEffect: IOEffect,
    tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect],
    axiomDecision(id = "DECISION-0833", reason = "Exit fact collapse boundary: runs the proof pipeline once and projects its canonical runOutcome.verdict onto the process exit. The pipeline's own pre-canonical (last-wave) exit is superseded; persist failures (INTERNAL_ERROR=2) pass through untouched", adr = "docs/adr/0001-fail-closed-result-type.md", introduced = "v34").} =
  ## `runProofPipeline` returns the canonical document; its exit is projected
  ## here, once, so no surface re-derives it from a different document.
  result = runProofPipeline(task, cwdOverride, shortcutStatePathOverride, planPath)
  if result.isOk():
    var proofReport = result.get()
    proofReport.exitCode = canonicalProofExitCode(proofReport.exitCode,
      json.parseJson(proofReport.outputJson))
    result = ok(proofReport)

const
  externalReplayClaimSchema* = "axiom.serde-isf64-replay-claim.v1"
    ## Legacy target-named envelope, retained for back compatibility with the
    ## is_f64 producer/state. New targets MUST emit the common envelope.
  externalReplayClaimCommonSchema* = "axiom.external-replay-claim.v1"
    ## Common external replay claim envelope. The schema names the ENVELOPE,
    ## never the target: `projection.specificationId` selects the adopted
    ## overlay and `projection.subjectId` selects the displayed unit. A new
    ## target adds overlay/grounds/probe only; a new schema is justified only
    ## when the envelope shape/semantics changes.
  externalReplayClaimSchemas* = [externalReplayClaimSchema,
    externalReplayClaimCommonSchema]
    ## The closed accepted-envelope set (never an open prefix/glob). A
    ## document with one of these schemas in $AXIOM_STATE_DIR/claims is an
    ## explicit request to project its already-derived clDisproved claim
    ## into the existing prove display/state carrier.

func replayClaimTextLines(projection, grounds: JsonNode): seq[string] {.raises: [].} =
  ## The §2.2 quartet line carrier, projected from the canonical observation
  ## record (claim projection subject + grounds observationQuartet). This is
  ## a serialization of already-decided evidence, not a new evidence source:
  ## the claim projection supplies the subject binding, the grounds record
  ## supplies the exact input / violated conjunct / replay observation.
  result = @[]
  let subject = projection{"subject"}
  let quartet = grounds{"anomaly"}{"observationQuartet"}
  let commit = subject{"commit"}.getStr("")
  let tree = subject{"tree"}.getStr("")
  let moduleSha = subject{"moduleSha256"}.getStr("")
  if commit.len > 0: result.add("replay.subjectGitRef=" & commit)
  if tree.len > 0: result.add("replay.treeMerkle=" & tree)
  if moduleSha.len > 0: result.add("replay.moduleSha256=" & moduleSha)
  let exactInput = quartet{"exactInput"}
  if not exactInput.isNil and exactInput.kind == JObject:
    for key, value in exactInput.fields:
      if value.kind == JString:
        result.add("input." & key & "=" & value.getStr(""))
      else:
        result.add("input." & key & "=" & $value)
  let violation = quartet{"violationStatement"}.getStr("")
  if violation.len > 0: result.add("propertyViolated=" & violation)
  let replayVerdict = grounds{"corroboration"}{"machineRef"}{"replayVerdict"}.getStr("")
  if replayVerdict.len > 0: result.add("replay.verdict=" & replayVerdict)
  let reproduction = quartet{"reproduction"}
  if not reproduction.isNil and reproduction.kind == JObject:
    for key in ["replayCommand", "toolchain", "hostPlatform", "source"]:
      let value = reproduction{key}.getStr("")
      if value.len > 0: result.add("replay." & key & "=" & value)

proc buildExternalReplayClaimCarrier*(projection, grounds, overlay: JsonNode;
    probe: BugVerdictSubjectIdentity; specRelPath, specId, unitKey: string):
    Result[tuple[runResult: CanonicalRunResult; display: JsonNode;
      findingEvidence: JsonNode], string] {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Projection of ONE already-decided replay claim into the existing display
  ## v3 + findingEvidence carrier shapes. The caller owns the probe and the
  ## grounds validation; this function only assembles the canonical machine
  ## row (the replay observation's FAIL), the §2.2 quartet lines, and the one
  ## governed unit block. The display builder re-reads the committed grounds
  ## record (the ONE attribution authority) — the claim outcome itself is
  ## never re-derived here.
  let lines = replayClaimTextLines(projection, grounds)
  if lines.len == 0:
    return err("external replay claim produced no counterexample lines (fail-closed)")
  let unitEvidence = %*{unitKey: {
    "claimOutcome": "clDisproved",
    "counterExample": lines}}
  let wave = %*{"nodeReports": @[%*{
    "nodeId": unitKey, "status": "failed",
    "cacheHit": false, "dependencyDepth": 0}]}
  let eligibility = %*{unitKey: "elProofCandidate"}
  var runResult = buildCanonicalRunResult(@[wave], eligibility, @[@[unitKey]])
  let unitLeg = collectUnitQuartet(runResult, unitEvidence, unitKey)
  if not unitLeg.quartetComplete:
    return err("external replay claim counterexample quartet is incomplete (fail-closed)")
  runResult.runOutcome = evaluateRunOutcome(runResult.runAccounting,
    NoObligationProvenance(universeEnumerated: true,
      source: "canonical_ogr_eligibility"), false,
    evidenceEstablished = machineEstablishedOf(unitLeg))
  if runResult.runOutcome.verdict != vrFail:
    return err("external replay claim machine row did not project to FAIL (fail-closed)")
  let unitBlock = buildBugVerdictDisplayJson(runResult, unitEvidence, probe,
    overlay, specRelPath, specId, unitKey)
  if unitBlock.isNil:
    return err("external replay claim display block could not be built (fail-closed)")
  let findingEvidence = %*{unitKey: {
    "claimOutcome": "clDisproved",
    "rowStatus": unitLeg.rowStatus,
    "machineVerdict": $runResult.runOutcome.verdict,
    "machineEstablished": machineEstablishedOf(unitLeg),
    "counterExample": unitLeg.quartetLines,
    "quartetPayloadDigest": unitLeg.quartetPayloadDigest,
    "subjectCommit": probe.commit,
    "subjectBlob": probe.blob}}
  ok((runResult: runResult, display: displayContainerJson(@[unitBlock]),
    findingEvidence: findingEvidence))

type
  ExternalReplayClaimOverlay = tuple[path, identity: string; raw: JsonNode]
  ExternalReplayClaimMatch = object
    projection, grounds, overlay: JsonNode
    probe: BugVerdictSubjectIdentity
    specRelPath, specId, unitKey: string

proc collectExternalReplayClaimOverlays(overlayDir: string):
    seq[ExternalReplayClaimOverlay] {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Parse the adopted-overlay candidates; a non-spec JSON document in
  ## config/claims is not this interface and is skipped.
  result = @[]
  for path in walkFiles(overlayDir / "*.json"):
    try:
      let raw = parseFile(path)
      let specRes = explicitSpecFromOverlay(raw)
      if specRes.isOk:
        result.add((path: path, identity: specRes.get().specIdentity, raw: raw))
    except CatchableError:
      discard  # axiom:best-effort(non-spec document in config/claims)

func claimProjectionSchemaMatches(projection: JsonNode): bool {.raises: [].} =
  not projection.isNil and projection.kind == JObject and
    projection{"schema"}.getStr("") in externalReplayClaimSchemas

func validateExternalReplayClaimCore(claimPath: string; projection: JsonNode):
    Result[tuple[specIdentity, unitKey: string], string] {.raises: [].} =
  ## A projection that IS this interface but is malformed fails closed; the
  ## schema-external documents are filtered by the caller and never reach here.
  let claim = projection{"claim"}
  let proj = projection{"projection"}
  if claim.isNil or claim.kind != JObject or proj.isNil or proj.kind != JObject:
    return err("external replay claim '" & claimPath &
      "' carries no claim/projection object (fail-closed)")
  if claim{"outcome"}.getStr("") != "clDisproved" or
      proj{"outcome"}.getStr("") != "clDisproved":
    return err("external replay claim '" & claimPath &
      "' is not clDisproved (fail-closed)")
  if claim{"solverEvidence"}.getBool(true):
    return err("external replay claim '" & claimPath &
      "' carries solverEvidence=true (fail-closed)")
  if not claim{"replayability"}.getBool(false):
    return err("external replay claim '" & claimPath &
      "' is not replayable (fail-closed)")
  let observation = projection{"observation"}
  if observation.isNil or observation.kind != JObject or
      observation{"expected"}.kind != JBool or
      observation{"observed"}.kind != JBool or
      observation{"expected"}.getBool() == observation{"observed"}.getBool():
    return err("external replay claim '" & claimPath &
      "' carries no observed mismatch (fail-closed)")
  let specIdentity = proj{"specificationId"}.getStr("")
  if specIdentity.len == 0:
    return err("external replay claim '" & claimPath &
      "' carries no specificationId (fail-closed)")
  let unitKey = proj{"subjectId"}.getStr("")
  if unitKey.len == 0:
    return err("external replay claim '" & claimPath &
      "' carries no subjectId (fail-closed)")
  ok((specIdentity: specIdentity, unitKey: unitKey))

proc resolveExternalReplayClaimMatch(claimPath: string; projection: JsonNode;
    specIdentity, unitKey: string; overlays: seq[ExternalReplayClaimOverlay];
    sourceRoot, repoRoot: string):
    Result[Option[ExternalReplayClaimMatch], string] {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## An adopted overlay + verified subject probe + committed grounds are the
  ## ONLY gate between a projection and the carrier. Not adopted / probe
  ## mismatch is not applicable (none); a matching-but-invalid record fails
  ## closed.
  var matchedOverlay = -1
  for i, candidate in overlays:
    if candidate.identity == specIdentity:
      matchedOverlay = i
      break
  if matchedOverlay < 0:
    return ok(none(ExternalReplayClaimMatch))
  let overlay = overlays[matchedOverlay].raw
  let subject = overlay{"subject"}
  if subject.isNil or subject.kind != JObject:
    return err("adopted claim overlay has no subject pin (fail-closed)")
  let pinnedCommit = subject{"commit"}.getStr("")
  let pinnedBlob = subject{"blobSha256"}.getStr("")
  let probe = probeSubjectIdentity(sourceRoot, overlay)
  if classifySubjectScope(pinnedCommit, pinnedBlob, probe) != scopeVerifiedMatch:
    return ok(none(ExternalReplayClaimMatch))
  let claimSubject = projection{"subject"}
  if claimSubject.isNil or claimSubject.kind != JObject or
      claimSubject{"commit"}.getStr("") != pinnedCommit or
      claimSubject{"moduleSha256"}.getStr("") != pinnedBlob:
    return err("external replay claim '" & claimPath &
      "' subject disagrees with the adopted overlay pin (fail-closed)")
  let specId = overlay{"specId"}.getStr("")
  if specId.len == 0:
    return err("adopted claim overlay has no specId (fail-closed)")
  let groundsPath = repoRoot / "data" / "bug_attribution" / (specId & ".json")
  if not fileExists(groundsPath):
    return err("grounds record absent for " & specId & " (fail-closed)")
  let grounds = parseFile(groundsPath)
  let assessment = assessGrounds(grounds, overlay)
  if not assessment.aValid or assessment.validationReason.len > 0:
    return err("grounds record for " & specId & " is unverified: " &
      assessment.validationReason)
  ok(some(ExternalReplayClaimMatch(
    projection: projection, grounds: grounds, overlay: overlay, probe: probe,
    specRelPath: "config/claims/" & lastPathPart(overlays[matchedOverlay].path),
    specId: specId, unitKey: unitKey)))

proc evaluateExternalReplayClaimProjection(claimPath: string;
    overlays: seq[ExternalReplayClaimOverlay]; sourceRoot, repoRoot: string):
    Result[Option[ExternalReplayClaimMatch], string] {.raises: [CatchableError],
    axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  var projection: JsonNode
  try:
    projection = parseFile(claimPath)
  except CatchableError as e:
    return err("external replay claim unreadable (" & claimPath & "): " & e.msg)
  if not claimProjectionSchemaMatches(projection):
    return ok(none(ExternalReplayClaimMatch))
  let coreRes = validateExternalReplayClaimCore(claimPath, projection)
  if coreRes.isErr():
    return err(coreRes.error)
  let core = coreRes.get()
  resolveExternalReplayClaimMatch(claimPath, projection, core.specIdentity,
    core.unitKey, overlays, sourceRoot, repoRoot)

proc persistExternalReplayClaimDisplay*(stateRoot, sourceRoot: string):
    Result[bool, string] {.raises: [CatchableError], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Consume the closed external replay claim projection(s) under
  ## `stateRoot/claims` and persist the existing display v3 + findingEvidence
  ## carrier for the adopted claim overlay they cite.
  ##
  ## The claim outcome is ALREADY derived by claim_authority (the projection
  ## is canonical); this proc never re-derives it. A projection that matches
  ## this subject but violates the interface fails closed; a projection for
  ## another subject (or an unadopted specification) is skipped.
  ## Returns ok(false) when no claim projection governs this run.
  let claimsDir = stateRoot / "claims"
  if not dirExists(claimsDir):
    return ok(false)
  let rootRes = findRepoRootStrict()
  if rootRes.isErr():
    return ok(false)
  let repoRoot = rootRes.get()
  let overlayDir = repoRoot / "config" / "claims"
  if not dirExists(overlayDir):
    return ok(false)
  let overlays = collectExternalReplayClaimOverlays(overlayDir)
  if overlays.len == 0:
    return ok(false)
  var matches: seq[ExternalReplayClaimMatch] = @[]
  for claimPath in walkFiles(claimsDir / "*.json"):
    let evalRes = evaluateExternalReplayClaimProjection(claimPath, overlays,
      sourceRoot, repoRoot)
    if evalRes.isErr():
      return err(evalRes.error)
    let matched = evalRes.get()
    if matched.isSome:
      matches.add(matched.get())
  if matches.len == 0:
    return ok(false)
  if matches.len > 1:
    return err("multiple external replay claims govern this subject (fail-closed)")
  let m = matches[0]
  let carrierRes = buildExternalReplayClaimCarrier(m.projection, m.grounds,
    m.overlay, m.probe, m.specRelPath, m.specId, m.unitKey)
  if carrierRes.isErr():
    return err(carrierRes.error)
  let carrier = carrierRes.get()
  let persisted = renderPersist(stateRoot / "logs" / "ax_proof_state.json",
    carrier.runResult, %*{"summary": {"totalNodes": 1}},
    %*{"scopeObservability": {}}, carrier.display, carrier.findingEvidence)
  if persisted.isErr():
    return err("external replay claim state persist failed: " & persisted.error)
  ok(true)

proc ingestCliPropositions(
    flags: AxProveFlags; target: var string
): tuple[ok: bool, err: CliError, intake: PropositionIntake]
    {.raises: [Exception, IOEffect], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Validate proposition intake, apply --subject/--witness gates, log its
  ## summary, and project its target.
  var intake = PropositionIntake()
  let proposals = flags.proposals
  let subjectArg = flags.subject.strip()
  if subjectArg.len > 0:
    let pinProblem = subjectPinProblem(subjectArg)
    if pinProblem.len > 0:
      return (false, CliError(kind: CliOutcome.INVALID_INPUT, msg: pinProblem), intake)
  let bindingModeRes = resolveSubjectBindingMode(flags.subjectBinding)
  if bindingModeRes.isErr():
    return (false, CliError(kind: CliOutcome.INVALID_INPUT, msg: bindingModeRes.error), intake)
  let bindingMode = bindingModeRes.get()
  if bindingMode == sbmExecutionBound and proposals.len == 0:
    return (false, CliError(kind: CliOutcome.INVALID_INPUT,
      msg: "--subject-binding execution-bound requires --proposals (or --spec) (fail-closed)"), intake)
  if proposals.len > 0:
    var bindingProjectRoot = ""
    # Issue #1783: a claim-v2 `replay` binding replays a generated witness
    # harness against the pinned source under the --project root; the
    # execution-bound mode additionally measures that checkout for identity.
    if flags.project.strip().len > 0:
      let candidateRoot = absolutePath(expandTilde(flags.project))
      if dirExists(candidateRoot):
        bindingProjectRoot = candidateRoot
    if bindingMode == sbmExecutionBound:
      if flags.project.strip().len == 0 or not dirExists(bindingProjectRoot):
        return (false, CliError(kind: CliOutcome.INVALID_INPUT,
          msg: "SUBJECT_BINDING_UNAVAILABLE: --subject-binding execution-bound requires --project <existing checkout directory> (fail-closed)"), intake)
    let intakeRes = ingestPropositionsFile(proposals,
      bindingMode = bindingMode, projectRoot = bindingProjectRoot)
    if intakeRes.isErr():
      return (false, CliError(kind: CliOutcome.INVALID_INPUT, msg: intakeRes.error), intake)
    intake = intakeRes.get()
    if subjectArg.len > 0:
      let pinRepo = subjectPinRepository(subjectArg)
      let pinCommit = subjectPinCommit(subjectArg)
      if pinRepo != intake.subjectRepository or
          pinCommit != intake.subjectCommit.toLowerAscii():
        return (false, CliError(kind: CliOutcome.INVALID_INPUT,
          msg: "SUBJECT_MISMATCH: --subject \"" & subjectArg &
            "\" != propositions subject \"" & intake.subjectRepository & "@" &
            intake.subjectCommit & "\""), intake)
    let witnessProblem = witnessRequirementProblem(flags.witness,
      intake.claimOutputs, intake.overlaySpecRelPaths.len)
    if witnessProblem.len > 0:
      return (false, CliError(kind: CliOutcome.INVALID_INPUT, msg: witnessProblem), intake)
    var incapableLines: seq[string] = @[]
    var diagnosticLines: seq[string] = @[]
    for seed in intake.incapableSeeds:
      incapableLines.add(seed.id & "=" & $seed.reason)
      let detail = incapableDetail(intake, seed.id)
      if detail.len > 0:
        diagnosticLines.add(seed.id & "=" & detail)
    logInfo("axiom_engine", "PROPOSITIONS_INTAKE: agent=" & intake.agentId &
      "/" & intake.agentVersion & " subject=" & intake.subjectRepository &
      "@" & intake.subjectCommit & " specs=" & intake.overlaySpecRelPaths.join(",") &
      " propositions=" & $intake.propositions.len &
      " incapable=[" & incapableLines.join(",") & "]" &
      (if diagnosticLines.len > 0:
        " claimDiagnostics=[" & diagnosticLines.join("; ") & "]"
      else: "") &
      " binding=" & $intake.subjectBindingMode &
      (if intake.subjectBindingMode == sbmExecutionBound:
        " measured=" & intake.effectiveSubjectRepository & "@" &
        intake.effectiveSubjectCommit & " claimRelation=" &
        intake.subjectBinding{"claimRelation"}.getStr("")
      else: ""))
    if flags.witness and intake.claimOutputs.len > 0:
      for co in intake.claimOutputs:
        let rw = co{"replayWitness"}
        var witnessLine = "no-counterexample-witness"
        if not rw.isNil and rw.kind == JObject:
          witnessLine = "modelDigest=" & rw{"modelDigest"}.getStr("") &
            " replay=" & rw{"unsupportedReason"}.getStr("")
        logInfo("axiom_engine", "PROPOSITION_WITNESS: id=" & co{"id"}.getStr("") &
          " outcome=" & co{"claimOutcome"}.getStr("") &
          " claimId=" & co{"claimId"}.getStr("") & " " & witnessLine)
    if target.len == 0:
      target = intake.target
    elif target != intake.target:
      return (false, CliError(kind: CliOutcome.INVALID_INPUT,
        msg: "--target \"" & target & "\" conflicts with the propositions target \"" &
             intake.target & "\" — pass one or the other, not both"), intake)
  (true, CliError(), intake)

func rustLaneCanonicalUnitId(row: JsonNode; idx: int): string {.raises: [].} =
  ## Stable canonical unit key for one Rust lane report row: the lane's own
  ## target name (owner-qualified Rust symbol, e.g. `subset_crate::checked_add_u8`).
  ## Single-target and batch runs of the same symbol map to the same unit key.
  if not row.isNil and row.kind == JObject:
    let name = row{"name"}.getStr("")
    if name.len > 0:
      return name
  "rust-target-" & $idx

func buildRustLaneCanonicalRun*(laneReport: JsonNode;
    reuseContext: ReuseVerificationContext):
    tuple[runResult: CanonicalRunResult, preRun: JsonNode,
          projections: JsonNode] {.raises: [].} =
  ## Canonical proof-state inputs for a Rust subject lane report
  ## (docs/spec/ci_result_contract.md "Rust subject-lane mapping"). Every
  ## report `targets[]` row becomes one REQUIRED canonical unit
  ## (`ogrGenerated` eligibility) with a fresh-invocation nodeReport row
  ## carrying the lane's status verbatim:
  ##   verified -> SATISFIED (FRESH) -> VDA PASS (basis PROVEN) when every
  ##               unit is verified and none failed/pending
  ##   failed   -> UNSATISFIED (proofFailedCount) -> VDA FAIL
  ##   unknown  -> PENDING -> VDA INCONCLUSIVE
  ##   error    -> PENDING -> VDA INCONCLUSIVE
  ## An empty target list yields zero REQUIRED units: VDA never decides PASS on
  ## an empty universe (INCONCLUSIVE). The verdict is decided by VDA only
  ## (`evaluateRunOutcome`) — this projection never writes a verdict itself.
  var eligibility = newJObject()
  var rows = newJArray()
  var dispatched: seq[string] = @[]
  let targets = laneReport{"targets"}
  if not targets.isNil and targets.kind == JArray:
    for i, row in targets.elems:
      if row.isNil or row.kind != JObject:
        continue
      let uid = rustLaneCanonicalUnitId(row, i)
      if uid.len == 0:
        continue
      eligibility[uid] = %"ogrGenerated"
      var nr = newJObject()
      nr["nodeId"] = %uid
      nr["status"] = %row{"status"}.getStr("")
      nr["cacheHit"] = %false
      rows.add(nr)
      dispatched.add(uid)
  var wave = newJObject()
  wave["nodeReports"] = rows
  wave["summary"] = %*{"totalNodes": rows.len}
  var runResult = buildCanonicalRunResult(@[wave], eligibility, @[dispatched],
    reuseContext)
  # A lane `failed` row exists ONLY for a replay-confirmed disproof
  # (classifyIssuanceBlock: `counterexampleConfirmed` — the counterexample was
  # replayed against the real subject and agreed). The unconfirmed kernel
  # decline (cvUnresolved precedent) classifies `unknown` (PENDING), never
  # `failed`. The canonical evidence-established signal for the Rust lane is
  # the all-carrier conjunction: every declared target row is a confirmed
  # disproof (`failed`) and there is at least one. A mixed batch with an
  # unknown/error/verified row stays FAIL/NONE (a state with any
  # non-established row never claims DISPROVED; persisted below as
  # findingEvidence machineEstablished=status=="failed").
  var rustEvidenceEstablished = dispatched.len > 0
  if not targets.isNil and targets.kind == JArray:
    for row in targets.elems:
      if row.isNil or row.kind != JObject:
        continue
      if row{"status"}.getStr("") != "failed":
        rustEvidenceEstablished = false
        break
  runResult.runOutcome = evaluateRunOutcome(runResult.runAccounting,
    NoObligationProvenance(), false,
    evidenceEstablished = rustEvidenceEstablished)
  var preRun = newJObject()
  preRun["summary"] = %*{"totalNodes": rows.len}
  preRun["eligibility"] = eligibility
  preRun["declaredRequired"] = %*dispatched
  (runResult, preRun, %*{"scopeObservability": %*{}})

func rustLaneDisplayUnit(row: JsonNode; idx: int): JsonNode {.raises: [].} =
  ## Display-only unit row for the Rust lane (never a verdict input): the
  ## canonical unit key (`targetSymbol`, the key ci diagnostics reads) plus the
  ## lane's own target facts (status, certificate path, IR hash, module).
  let unitId = rustLaneCanonicalUnitId(row, idx)
  var unit = newJObject()
  unit["targetSymbol"] = %unitId
  unit["status"] = %""
  unit["reason"] = %""
  if not row.isNil and row.kind == JObject:
    unit["status"] = %row{"status"}.getStr("")
    unit["reason"] = %row{"reason"}.getStr("")
    for key in ["module", "irHash", "certPath", "disproofCertPath",
                "blockStage", "reused"]:
      let v = row{key}
      if not v.isNil:
        unit[key] = v
  unit

func buildRustLaneDisplay*(laneReport: JsonNode; intake: PropositionIntake;
    runVerdict: string): JsonNode {.raises: [].} =
  ## Rust-lane display block (display-only; never a verdict input). Units are
  ## the lane's own target rows keyed by `targetSymbol`; when the run consumed
  ## a propositions document the container also carries the proposition rollup
  ## (the same `proposition-rollup-v1` shape the Nim display container uses,
  ## projected conservatively from the lane row status + VDA run verdict:
  ## verified under PASS -> NOT_DISPROVED, failed -> DISPROVED, else UNKNOWN).
  var units = newJArray()
  var rowStatus = initTable[string, string]()
  let targets = laneReport{"targets"}
  if not targets.isNil and targets.kind == JArray:
    for i, row in targets.elems:
      if row.isNil or row.kind != JObject:
        continue
      let unit = rustLaneDisplayUnit(row, i)
      units.add(unit)
      rowStatus[unit{"targetSymbol"}.getStr("")] = row{"status"}.getStr("")
  var container = %*{
    "schemaVersion": %"rust-lane-display-v1",
    "subjectLane": %"rust",
    "units": units
  }
  if intake.propositions.len > 0:
    var rollup: seq[PropositionRollupDisplay] = @[]
    for p in intake.propositions:
      var seedReason = none(PropositionCapabilityReason)
      for seed in intake.incapableSeeds:
        if seed.id == p.id:
          seedReason = some(seed.reason)
          break
      if seedReason.isSome:
        rollup.add(PropositionRollupDisplay(
          id: p.id,
          capabilityStatus: propositionCapabilityIncapableSpelling,
          capabilityReason: $seedReason.get,
          capabilityDetail: incapableDetail(intake, p.id),
          attempted: false, verdict: ""))
        continue
      if p.form == pfClaim:
        # Structured claim IR v2: the display projects the intake-evaluated
        # claim output (fail-closed INCAPABLE when absent) — never the lane.
        let claimRollup = claimPropositionRollup(intake, p)
        if claimRollup.isSome:
          rollup.add(claimRollup.get)
        else:
          rollup.add(PropositionRollupDisplay(
            id: p.id,
            capabilityStatus: propositionCapabilityIncapableSpelling,
            capabilityReason: $pcrClaimLaneNotEquipped,
            attempted: false, verdict: ""))
        continue
      let status = rowStatus.getOrDefault(p.target, "")
      if status.len == 0:
        rollup.add(PropositionRollupDisplay(
          id: p.id,
          capabilityStatus: propositionCapabilityCapableSpelling,
          attempted: false, verdict: ""))
        continue
      let verdict =
        if status == "verified" and runVerdict == "PASS":
          propositionNotDisprovedSpelling
        elif status == "failed":
          propositionDisprovedSpelling
        else:
          propositionUnknownSpelling
      rollup.add(PropositionRollupDisplay(
        id: p.id,
        capabilityStatus: propositionCapabilityCapableSpelling,
        attempted: true, verdict: verdict))
    container["propositionRollupSchemaVersion"] = %propositionRollupSchemaVersion
    container["propositions"] = propositionsToJson(rollup)
  container

proc persistRustLaneCanonicalState*(stateRoot, projectAbs: string;
    laneReport: JsonNode; intake: PropositionIntake):
    Result[string, CliError] {.
    raises: [Exception, IOEffect], axiomEffect: IOEffect,
    tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Persist the canonical proof state for an in-contract Rust lane run
  ## (docs/spec/ci_result_contract.md "Rust subject-lane mapping"): the state
  ## is the same `axiom.report.v1` document read by `ax report --json` and
  ## `ax report --ci-result` (VDA-decided runOutcome, executionIdentity
  ## measured against the subject root, measured runSubject, and the P1/P2
  ## subjectBinding/proposals provenance records when the run came from
  ## --proposals). A checkout that moved since the execution-bound intake fails
  ## closed (SUBJECT_MISMATCH); a persist failure is INTERNAL_ERROR (exit 2).
  let runSubject = resolveRunSubject(projectAbs)
  let provenanceRes = resolveSubjectProvenanceNodes(intake, projectAbs, runSubject)
  if provenanceRes.isErr():
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg: provenanceRes.error))
  var reuseContext: ReuseVerificationContext
  try:
    reuseContext = captureRunReuseContext(projectAbs)
  except CatchableError as e:
    return err(CliError(kind: CliOutcome.INTERNAL_ERROR,
      msg: "rust lane execution identity measurement failed: " & e.msg))
  let canonical = buildRustLaneCanonicalRun(laneReport, reuseContext)
  var claimOutputsNode: JsonNode = nil
  if intake.claimOutputs.len > 0:
    claimOutputsNode = newJArray()
    for item in intake.claimOutputs:
      claimOutputsNode.add(item)
  let statePath = stateRoot / "logs" / "ax_proof_state.json"
  let display = buildRustLaneDisplay(laneReport, intake,
    $canonical.runResult.runOutcome.verdict)
  var rustFindingEvidence: JsonNode = nil
  let targets = laneReport{"targets"}
  if not targets.isNil and targets.kind == JArray:
    rustFindingEvidence = newJObject()
    for i, row in targets.elems:
      if row.isNil or row.kind != JObject:
        continue
      let uid = rustLaneCanonicalUnitId(row, i)
      if uid.len == 0:
        continue
      let status = row{"status"}.getStr("")
      # A lane `failed` row is replay-confirmed by construction (only
      # `counterexampleConfirmed` classifies `failed`); the lane report carries
      # no §2.2 quartet payload, so counterExample stays empty (never
      # fabricated) and the persisted conjunction fact is machineEstablished.
      let established = status == "failed"
      rustFindingEvidence[uid] = %*{
        "claimOutcome": (if status == "verified": "clProved"
                         elif status == "failed": "clDisproved" else: ""),
        "rowStatus": status,
        "machineVerdict": $canonical.runResult.runOutcome.verdict,
        "machineEstablished": established,
        "counterExample": @[],
        "quartetPayloadDigest": "",
        "subjectCommit": (if runSubject.isNil: ""
                          else: runSubject{"commit"}.getStr("")),
        "subjectBlob": ""}
  let persisted = renderPersist(statePath, canonical.runResult,
    canonical.preRun, canonical.projections,
    display = display,
    findingEvidence = rustFindingEvidence, freshness = nil,
    unitEvidenceRefs = nil,
    runSubject = runSubject, claimOutputs = claimOutputsNode,
    subjectBinding = provenanceRes.get.subjectBindingNode,
    proposalsMeta = provenanceRes.get.proposalsNode)
  if persisted.isErr():
    return err(CliError(kind: CliOutcome.INTERNAL_ERROR,
      msg: "rust lane canonical state persist failed: " & persisted.error))
  ok(statePath)

proc setupAxiomEngineProjectContext(flags: AxProveFlags;
    intake: PropositionIntake = PropositionIntake()):
    tuple[projectAbs: string, subject: VerificationSubject,
          usedFallback: bool, hasSubmodules: bool, stateRoot: string,
          done: bool, ok: bool, err: CliError, report: ProofReport]
    {.raises: [Exception, IOEffect], axiomEffect: IOEffect,
      tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Resolve an explicit project root and dispatch Cargo subject lanes.
  var projectAbs = ""
  var subject = default(VerificationSubject)
  var usedFallback = false
  var hasSubmodules = false
  var stateRoot = ""
  if flags.project.len > 0:
    projectAbs = absolutePath(expandTilde(flags.project))
    if not dirExists(projectAbs):
      return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
        true, false,
        CliError(kind: CliOutcome.INVALID_INPUT,
          msg: "[AXIOM] --project requires an existing directory: " & flags.project),
        ProofReport())
    let stateRootRes = requireProjectStateRoot(getEnv("AXIOM_STATE_DIR", ""))
    if stateRootRes.isErr():
      return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
        true, false, stateRootRes.error, ProofReport())
    stateRoot = stateRootRes.get()
    if fileExists(projectAbs / "Cargo.toml"):
      if flags.backend == "kani":
        let kaniRes = runKaniLaneCli(projectAbs, stateRoot, flags.target,
                                     flags.features)
        if kaniRes.isErr():
          return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
            true, false, kaniRes.error, ProofReport())
        let kani = kaniRes.get()
        return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
          true, true, CliError(), ProofReport(
            outputJson: kani.outputJson,
            logLines: kani.logLines,
            exitCode: kani.exitCode,
            emitJson: not isatty(stdout)))
      let bindingModeRes = resolveSubjectBindingMode(flags.subjectBinding)
      if bindingModeRes.isErr():
        return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
          true, false,
          CliError(kind: CliOutcome.INVALID_INPUT, msg: bindingModeRes.error),
          ProofReport())
      let laneRes = runRustLaneCli(projectAbs, stateRoot, flags.target,
        bindSubjectCommit = bindingModeRes.get() == sbmExecutionBound)
      if laneRes.isErr():
        return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
          true, false, laneRes.error, ProofReport())
      let lane = laneRes.get()
      var laneReport: JsonNode
      try:
        laneReport = json.parseJson(lane.outputJson)
      except CatchableError as e:
        return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
          true, false,
          CliError(kind: CliOutcome.INTERNAL_ERROR,
            msg: "rust lane report unreadable for canonical state persist: " & e.msg),
          ProofReport())
      let persistRes = persistRustLaneCanonicalState(stateRoot, projectAbs,
        laneReport, intake)
      if persistRes.isErr():
        return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
          true, false, persistRes.error, ProofReport())
      let claimState = persistExternalReplayClaimDisplay(stateRoot, projectAbs)
      if claimState.isErr():
        return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
          true, false,
          CliError(kind: CliOutcome.INTERNAL_ERROR, msg: claimState.error),
          ProofReport())
      var laneLogs = lane.logLines
      laneLogs.add("[AXIOM][rust-lane] canonical proof state persisted: " &
        persistRes.get())
      if claimState.get():
        laneLogs.add("[AXIOM][rust-lane] external replay claim state persisted: " &
          stateRoot / "logs" / "ax_proof_state.json")
      return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
        true, true, CliError(), ProofReport(
          outputJson: lane.outputJson,
          logLines: laneLogs,
          exitCode: lane.exitCode,
          emitJson: not isatty(stdout)))
    if flags.backend == "kani":
      return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
        true, false,
        CliError(kind: CliOutcome.INVALID_INPUT,
          msg: "[AXIOM] --backend kani requires a Cargo.toml subject: " & projectAbs),
        ProofReport())
    let subjRes = buildVerificationSubject(projectAbs)
    if subjRes.isErr():
      return (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
        true, false,
        CliError(kind: CliOutcome.INVALID_INPUT,
          msg: "[AXIOM] subject load failed: " & subjRes.error),
        ProofReport())
    subject = subjRes.get()
    usedFallback = collectSubjectFileSet(projectAbs).usedFallback
    hasSubmodules = subjectFlagHasSubmodules
    discard VerificationRun(
      subject: subject,
      axiomRevision: AxiomEngineVersionHash,
      environmentIdentity: "fallback=" & (if usedFallback: "walkDirRec" else: "git-ls-files") &
        ";submodules=" & (if hasSubmodules: "true" else: "false") & ";stateDir=set",
      stateRoot: stateRoot,
      executionWorkspace: ""
    )
  (projectAbs, subject, usedFallback, hasSubmodules, stateRoot,
   false, true, CliError(), ProofReport())

proc loadAxiomEngineVaultConfig(projectAbs: string): string
    {.raises: [Exception, IOEffect], axiomEffect: IOEffect,
      tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Resolve axiom.toml, return prove.vault_dir, and seed Leanstral env vars.
  let tomlPath = block:
    if projectAbs.len > 0 and fileExists(projectAbs / "axiom.toml"):
      projectAbs / "axiom.toml"
    else:
      let rootRes = findRepoRootStrict()
      if rootRes.isOk():
        let root = rootRes.get()
        if fileExists(root / "config" / "axiom.toml"): root / "config" / "axiom.toml"
        else: root / "axiom.toml"
      else: ""
  let proveConfig = loadTomlConfigIfPresent(tomlPath).getSection("prove")
  result = proveConfig.getString("vault_dir", "")
  let leanstralConfig = loadTomlConfigIfPresent(tomlPath).getSection("leanstral")
  if getAxiomEnv(evLlmApiUrl).len == 0:
    let url = leanstralConfig.getString("api_url", "")
    if url.len > 0:
      putEnv("AXIOM_LLM_API_URL", url)
  if getAxiomEnv(evLlmModel).len == 0:
    let model = leanstralConfig.getString("model", "")
    if model.len > 0:
      putEnv("AXIOM_LLM_MODEL", model)
  if getAxiomEnv(evLlmApiKey).len == 0:
    let key = leanstralConfig.getString("api_key", "")
    if key.len > 0:
      putEnv("AXIOM_LLM_API_KEY", key)

proc persistCapsuleSubjectFingerprint(stateRootForRuntimeMeta, subjectFingerprint: string) {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Persist the measured subject source fingerprint for the separate
  ## `ax cert capsule-export` follow-up command (ADR-0125 D1/D4). The sidecar
  ## never enters the report schema or any verdict and never changes the prove
  ## exit/runOutcome.
  if subjectFingerprint.len == 0:
    return
  let capsuleStateRoot = if stateRootForRuntimeMeta.len > 0:
    stateRootForRuntimeMeta
  else:
    getEnv("AXIOM_STATE_DIR", "").strip()
  if capsuleStateRoot.len == 0:
    return
  if not (capsuleStateRoot / "capsule-replay" / "subject-fingerprint").startsWith(capsuleStateRoot):
    return
  let dir = capsuleStateRoot / "capsule-replay"
  try:
    createDir(dir)
    writeFile(dir / "subject-fingerprint", subjectFingerprint & "\n")
  except CatchableError: # axiom:best-effort(subject fingerprint sidecar write; capsule-export fails closed when absent)
    discard

proc runAxiomEngineCli*(
  args: seq[string];
  cwdOverride: string  = "";
  shortcutStatePathOverride: string = "";
  updateLock: bool = false
): Result[ProofReport, CliError] {.raises: [Exception, IOEffect], axiomEffect: IOEffect, tags: [TimeEffect, RootEffect, AxiomIOEffect, IOEffect].} =
  ## Unified entry point for `ax prove`.
  let flagsRes = parseAxProveFlags(args)
  if flagsRes.isErr():
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg: flagsRes.error))
  var flags = flagsRes.get()
  if flags.spec.len > 0:
    if flags.proposals.len > 0:
      return err(CliError(kind: CliOutcome.INVALID_INPUT,
        msg: "[AXIOM] pass either --proposals or --spec, not both"))
    if flags.subject.strip().len == 0:
      return err(CliError(kind: CliOutcome.INVALID_INPUT,
        msg: "[AXIOM] --spec requires --subject <owner/repo>@<commit>"))
    flags.proposals = flags.spec
  if flags.subject.strip().len > 0 and flags.proposals.len == 0:
    return err(CliError(kind: CliOutcome.INVALID_INPUT,
      msg: "[AXIOM] --subject requires --spec or --proposals"))
  var capture: AttemptCapture
  var receiptRoot: string
  let runIdCount = args.count("--run-id")
  let attemptCount = args.count("--run-attempt")
  if runIdCount > 0 or attemptCount > 0:
    let label = attemptLabel(flags.runId, flags.runAttempt)
    if label.isErr or runIdCount != 1 or attemptCount != 1 or not flags.fresh or
        flags.project.len > 0 or flags.backend.len > 0 or flags.legacyUap or flags.proposals.len > 0:
      return err(CliError(kind: CliOutcome.INVALID_INPUT,
        msg: "selected receipts require --fresh, a single valid --run-id and --run-attempt, and repository-local Nim"))
    let cwd = getCurrentDir()
    let root = repoRootForPath(cwd)
    if root.len == 0 or absolutePath(root) != cwd or
        (cwdOverride.len > 0 and absolutePath(cwdOverride) != cwd):
      return err(CliError(kind: CliOutcome.INVALID_INPUT, msg: "start a selected attempt at the product root"))
    receiptRoot = absolutePath(activeJournalRoot(root))
    let path = attemptReceiptPath(receiptRoot, label.get)
    if fileExists(path) or dirExists(path) or symlinkExists(path):
      return err(CliError(kind: CliOutcome.INVALID_INPUT, msg: "attempt already published: " & path))
    capture = beginAttempt(label.get)
  if flags.backend.len > 0 and flags.backend notin ["charon", "kani"]:
    return err(CliError(kind: CliOutcome.INVALID_INPUT,
      msg: "[AXIOM] --backend must be one of: charon, kani"))
  if flags.backend == "kani" and flags.project.len == 0:
    return err(CliError(kind: CliOutcome.INVALID_INPUT,
      msg: "[AXIOM] --backend kani requires --project <cargo-harness>"))
  if flags.backend != "kani" and flags.features.len > 0:
    return err(CliError(kind: CliOutcome.INVALID_INPUT,
      msg: "[AXIOM] --features is only valid with --backend kani"))
  # ── BYO-Agent propositions intake (docs/spec/byo_agent_proposition_contract.md) ──
  # A fail-closed intake gate, not an engine lane: validate the propositions
  # document → resolve its lane-form specIds against the committed catalog
  # (unresolvable/claim-form propositions become INCAPABLE capability seeds,
  # not rejections) → install the runtime registry overlay under
  # $AXIOM_STATE_DIR/specs for the resolvable ones → project the
  # propositions' single target onto the existing --target filter. A
  # document-level rejection is INVALID_INPUT (exit 3); per-proposition
  # INCAPABLE facts ride the intake result into the report's
  # display.propositions[] rollup and the run completes in-contract.
  let propositionResult = ingestCliPropositions(flags, flags.target)
  if not propositionResult.ok:
    return err(propositionResult.err)
  var propositionIntake = propositionResult.intake
  # ── §10: --project explicit subject root (fail-closed w/o AXIOM_STATE_DIR) ──
  let projectSetup = setupAxiomEngineProjectContext(flags, propositionIntake)
  if projectSetup.done:
    if projectSetup.ok:
      return ok(projectSetup.report)
    return err(projectSetup.err)
  let projectAbs = projectSetup.projectAbs
  let subjectForRuntimeMeta = projectSetup.subject
  let usedFallbackForRuntimeMeta = projectSetup.usedFallback
  let hasSubmodulesForRuntimeMeta = projectSetup.hasSubmodules
  let stateRootForRuntimeMeta = projectSetup.stateRoot
  ## WP2-a: Gate external-subject execution path when --project is active.
  if projectAbs.len > 0:
    setExternalSubjectMode(true)
  # Wire --legacy-uap flag to loop driver
  setLegacyUapMode(flags.legacyUap)
  # AGENT-D: Wire --workers flag to loop driver via env var
  if flags.workers > 0:
    putEnv("AXIOM_PROVE_WORKERS", $flags.workers)
  # Wire --smt-timeout flag to solver via env var (Per-Phase Clamp)
  if flags.smtTimeout > 0:
    putEnv("AXIOM_SMT_TIMEOUT", $flags.smtTimeout)
  # Populate runtime axiom registry from compile-time collected entries
  generateAxiomInit()
  static:
    const MIN_AXIOMS = 150
    when axiomRegistry.len < MIN_AXIOMS:
      {.error: "Axiom Registry Deficit: " & $axiomRegistry.len &
               " axioms, minimum " & $MIN_AXIOMS & " required.".}
  initRegistryLookup()  # Build O(1) lookup table for Task-Injected Pipeline
  # Load config defaults from axiom.toml
  # §1b:40 root resolution (productization contract): AXIOM_ROOT env first,
  # else the anchor walk up from the binary location (first
  # .axiom_root terminates) — the same strict seam the catalog
  # read uses (findRepoRootStrict, VS-2 §2.3 amendment). A --project subject
  # carrying its own axiom.toml still wins. The anchored root resolves the
  # canonical `config/axiom.toml` first (Axiom-owned layout) and falls back to
  # a root `axiom.toml` (subject-project contract). The CWD-relative join is
  # gone: CWD is convenience, never identity (§10). A tree-external anchor miss
  # yields the optional EMPTY config — every prove-consumed field carries a
  # safe default; fail-closed (§1b:40, Q-013) governs catalog reads, not
  # the optional toml.
  let configVaultDir = loadAxiomEngineVaultConfig(projectAbs)

  let emitJson = not isatty(stdout)
  let taskRes = buildProofTask(flags, configVaultDir, emitJson)
  if taskRes.isErr():
    return err(CliError(kind: CliOutcome.INVALID_INPUT, msg: taskRes.error))
  var task = taskRes.get()
  task.attemptCapture = capture
  task.propositionIntake = propositionIntake

  # §10 source-root precedence: --project-abs-path > cwdOverride > getCurrentDir()
  let effectiveCwdOverride = if projectAbs.len > 0: projectAbs else: cwdOverride

  let pipelineRes = runProofPipelineWithExit(task, effectiveCwdOverride, shortcutStatePathOverride, flags.plan)
  if pipelineRes.isErr():
    return err(toCliError(pipelineRes.error))
  var proofReport = pipelineRes.get()

  let cwd = if effectiveCwdOverride.len > 0: effectiveCwdOverride else: getCurrentDir()
  let reportJson = json.parseJson(proofReport.outputJson)
  # ── EXIT FACT COLLAPSE (productization_contract §7) ─────────────────────
  # The pipeline returned its canonical tail; the exit is projected once from
  # `runOutcome.verdict` at the I/O boundary (see runProofPipelineWithExit).
  # The I/O axis stays distinct: a persist failure keeps its exit 2.
  # LEGACY-LABEL read: summary.vkd was renamed to verifiedRatio (Phase 3 label
  # cleanup). This is the cumulative full-function success rate over |Kernel|=40,
  # NOT canonical VKD (which lives in metrics.vkd, wired in report_cli.nim).
  let asiValue = reportJson{"summary"}{"verifiedRatio"}.getFloat(0.0)
  let vkdFixed4 = exportAsiFixed4(initAsiRatio(asiValue).get(defaultAsiRatio()))
  # P0: reuse the global symbol graph when the GraphInputFingerprint matches a
  # previously validated, materialized snapshot (I1/I2), avoiding the per-run
  # full .nim/.lean walk + hash. `graphReused` tells the commit step that the
  # on-disk snapshot is already current, so it can skip redundant re-materialization
  # while keeping I3 unconditional side effects. Any doubt -> full rebuild (fail-closed).
  let graphHydrationStartMs = getMonoTime().ticks
  let (graph, graphReused) = loadOrBuildGlobalSymbolGraph(cwd)
  logStage(skTopology, "", "graph hydration completed", elapsedMs=int((getMonoTime().ticks - graphHydrationStartMs) div 1_000_000))
  # X1 canonical boundary: TrustCommit reads the CANONICAL projection
  # (UniverseIntegrityProjection from the merged rows) instead of the
  # last-wave report — wave-1 verified units now reach the TrustCommit
  # (natural consequence of the canonical boundary migration).
  let commitStartMs = getMonoTime().ticks
  let commitRes = commitUniverseIntegrityAndLock(cwd, graph, vkdFixed4, caller = AuthorizedLockCaller, updateLock = updateLock or flags.updateLock, graphReused = graphReused, nodeReports = UniverseIntegrityProjection(proofReport.canonicalRunResult))
  logStage(skReport, "", "commit completed", elapsedMs=int((getMonoTime().ticks - commitStartMs) div 1_000_000))
  if commitRes.isErr():
    return err(CliError(kind: CliOutcome.INTERNAL_ERROR, msg: commitRes.error))

  if not capture.isNil:
    let published = publishAttempt(receiptRoot, capture, proofReport.selectedUnits,
      proofReport.selectedScopeDigest, proofReport.canonicalRunResult, proofReport.runSubject)
    if published.isErr:
      return err(CliError(kind: CliOutcome.INTERNAL_ERROR, msg: published.error))
    proofReport.logLines.add("Selected attempt " & flags.runId & "/" & flags.runAttempt &
      " seal: " & published.get)
    reportJson["selectedAttempt"] = %*{"runId": flags.runId, "attempt": flags.runAttempt,
      "seal": published.get}
    proofReport.outputJson = renderJsonMultiline(reportJson)

  # §10/D3: subject identity projection in runtimeMeta (excluded from canonical byte-comparison).
  if projectAbs.len > 0:
    let stateRootPresent = stateRootForRuntimeMeta.len > 0
    reportJson["runtimeMeta"] = %*{
      "subject": %*{
        "sourceFingerprint": subjectForRuntimeMeta.sourceFingerprint,
        "lockfileDigest": subjectForRuntimeMeta.lockfileDigest,
        "dependencyFingerprint": subjectForRuntimeMeta.dependencyFingerprint,
        "toolchainFingerprint": subjectForRuntimeMeta.toolchainFingerprint,
        "hasSubmodules": hasSubmodulesForRuntimeMeta,
        "discoveryFallback": usedFallbackForRuntimeMeta,
        "stateRootPresent": stateRootPresent
      }
    }
    proofReport.outputJson = renderJsonMultiline(reportJson)

  persistCapsuleSubjectFingerprint(stateRootForRuntimeMeta, subjectForRuntimeMeta.sourceFingerprint)
  ok(proofReport)
{.pop.}
