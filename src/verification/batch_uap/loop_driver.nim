import core/trusted/layer_declaration
axiomLayer "infrastructure"
import core/trusted/[assurance_profile, claim_authority]
import core/types/solver_types as coreSolverTypes

from core/types/asi_types import computeRelaxedThreshold
import core/[axiom_pragmas, contracts/universal_pipeline_contract, function_verification_summary, orchestration/pipeline_dispatch, orchestrator/orchestrator_types, orchestrator/orchestrator_vault, parsers/safe_parsers, pipeline_core_types, proof/proof_budget, proof/source_fingerprint, results, sorter/sorter_core, sync/sync_utils_resource, topology/topology_engine, trusted/stdlib_shield, trusted/verification_result_types, types/refactor_task_types, types/solver_types, utils/constants, crypto/hash_kernel]
import std/[algorithm, json, math, monotimes, options, os, sets, strutils, tables]
import verification/[obligation/lean_kernel_boundary, batch_uap/ir_pipeline_runner, batch_uap/private/request_builder, certificate_hydration, cert_promotion, certificate_eligibility, cert_writer, certificate_identity, pipeline_state_types, solver/z3_pool, unified_trajectory, universal_pipeline, obligation/obligation_ir, obligation/obligation_types, obligation/lean_evidence, obligation/kernel_acceptance_authority, lean_lsp_compiler]
import infrastructure/[logging_facade, process_utils]
import verification/batch_uap/certificate_hydration_runner
import verification/batch_uap/instrumentation
import verification/batch_uap/loop_depth_scheduler
import verification/batch_uap/loop_topology
import verification/batch_uap/pbt_adapter
import verification/io_axiom_builder
import verification/batch_uap/stages
import verification/batch_uap/private/types
import sieve/sieve_refactor_bridge
import checksums/sha2
import engine/proof_aggregator

export types.BatchUapReport, types.BatchUapProgressSink
export loop_depth_scheduler.FingerprintWorkItem, loop_depth_scheduler.FingerprintResult

# ── Phase 3C: Legacy UAP routing flag ────────────────────────────────
var useLegacyUap* = false
proc setLegacyUapMode*(enabled: bool)  = useLegacyUap = enabled

# ── Batch UAP Typestate Pipeline (Phase 3B) ──────────────────────────
## Typestate pipeline for per-node verification. Each stage transforms
## a payload through a linear state machine: UnverifiedInput →
## CachedPayload → BudgetedPayload → ProvenOutput.
## Early exits (cache hit, pre-sieve block, timeout) are encoded as flags
## in the payload, checked by runBatchUapOrchestration for side effects.

type
  UnverifiedInput* = object
    item*: SorterWorkItem
    nodeIdStr*: string
    matchingReq*: OrchestrationProofRequest
    parts*: NodeIdParts
    nodeTf*: string

  CachedPayload* {.requiresInit.} = object
    nodeId*: SorterNodeId
    nodeIdStr*: string
    uapReq*: UniversalPipelineRequest
    nodeTf*: string
    cacheHit*: bool
    blocked*: bool
    verified*: bool
    summary*: FunctionVerificationSummary
    uapOutput*: UniversalPipelineResult
    sieveProbability*: float
    nestingDepth*: int
    refactorTrigger*: RefactorTask
    hasRefactorTrigger*: bool
    ## VS-1: the shared pre-sieve/blocked decision (stages.decidePreSieveNode),
    ## computed once in stage1CacheCheck and consumed by the driver below --
    ## the driver re-derives nothing, so the sequential and parallel paths
    ## cannot diverge on the admission rule.
    preSieveDecision*: PreSieveNodeDecision

  BudgetedPayload* {.requiresInit.} = object
    nodeId*: SorterNodeId
    nodeIdStr*: string
    uapReq*: UniversalPipelineRequest
    uapOutput*: UniversalPipelineResult
    summary*: FunctionVerificationSummary
    verified*: bool
    ## Canonical CHC/Spacer inductive proof of a symbolic-bound loop: SOFT
    ## TRUTH. Carried to stage 3 so the node is reported as
    ## orchestrationInductiveValid (never Lean kernel orchestrationVerified)
    ## and its certificate remains certZ3Candidate (not VKD-admissible).
    inductiveValid*: bool = false
    timedOut*: bool
    skipReason*: ObligationSkipReason  ## canonical skip classification (DEBT#422)
    skipDetail*: string  ## detail payload for osrObligationTerminal (ogr reason); "" otherwise
    solverMs*: int64
    complexity*: float  ## Cyclomatic complexity from IR pipeline
    obligationVerdict*: Option[ObligationVerdictInfo]  ## P6: carries the actual
      ## obligation-generation verdict (ogrGenerated with real count, or a
      ## terminal/non-generated verdict) into the final node report and the
      ## persisted certificate. Preserved so UAP-verified certs are honest
      ## about WHAT obligation set was proven (missing obligation ≠ PASS).
    ## S2: canonical evidence — populated only when the canonical Lean
    ## verification path produced a genuine KAA.  None on all other paths.
    evidence*: Option[CanonicalLeanEvidence] = none(CanonicalLeanEvidence)
    ## S4-S5 PROPOSITION_DISPROVED payload for a negative certificate.
    counterExample*: seq[string] = @[]
    ## VS-1.3 claim-bound certificate binding: the IR-derived VerifiedClaim
    ## (claim-v1) proven by this node's canonical evidence. None on legacy and
    ## non-evidence terminals.
    verifiedClaim*: Option[VerifiedClaim] = none(VerifiedClaim)

  ProvenOutput* {.requiresInit.} = object
    nodeId*: SorterNodeId
    nodeIdStr*: string
    report*: OrchestrationNodeReport
    summary*: FunctionVerificationSummary
    uapOutput*: UniversalPipelineResult
    verified*: bool
    complexity*: float  ## Cyclomatic complexity from IR pipeline
    certInput*: FinalReportCertInput

func normalizeScopeModulePathAt(rawPath, cwd: string): string {.
    raises: [], tags: [].} =
  ## Pure core of `normalizeScopeModulePath` — the repo root is an explicit
  ## input instead of an ambient process property, so callers that must be
  ## side-effect free (the execution-scope slice) can reuse the exact same
  ## rule. `relativePath` is not usable here (RootEffect); for the canonical
  ## absolute line-info filenames Nim produces, a lexical cwd-prefix strip is
  ## equivalent: a path outside the repo yields "" (fail-closed attribution).
  var modulePath = rawPath
  if modulePath.startsWith("src/"):
    discard
  elif modulePath.startsWith("/"):
    let prefix = if cwd.len == 0: ""
                 elif cwd.endsWith("/"): cwd
                 else: cwd & "/"
    if prefix.len > 0 and modulePath.startsWith(prefix):
      let rel = modulePath[prefix.len .. ^1]
      modulePath = if rel.startsWith("src/"): rel else: ""
    else:
      modulePath = ""
  elif modulePath.find('/') >= 0:
    discard
  else:
    if not modulePath.endsWith(".nim"):
      modulePath = ""
  modulePath

proc normalizeScopeModulePath*(rawPath: string): string {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Repo-relative module-path normalization for IR-result attribution --
  ## mirrors scopeRelativeModulePath (axiom_engine vault sync): kernel entries
  ## registered via {.axiom.} carry line-info filenames that may be absolute,
  ## while node ids and synthesized overlay entries carry repo-relative paths.
  ## An absolute path outside the current repo root normalizes to "" (no
  ## attribution — fail-closed direction: unmatched evidence never attaches).
  ## A bare subject-relative module name ("absval.nim") IS a module identity:
  ## external subjects are discovered by file name and the external
  ## materializer records exactly that sourcePath, so it passes through --
  ## attribution still requires the normalized path to equal the node's
  ## module, so a foreign non-module string keeps failing to attach.
  var cwd = ""
  try:
    cwd = getCurrentDir()
  except CatchableError:
    cwd = ""
  normalizeScopeModulePathAt(rawPath, cwd)

func scopeIrEntriesToRequiredKeys*(entries: seq[ValidatedIrEntry];
    requiredKeys: HashSet[string]; cwd: string): seq[ValidatedIrEntry] {.
    raises: [], tags: [].} =
  ## Execution-scoping slice (admissible_candidate_selection §5: `--limit` is
  ## the proof-attempt budget; the VKD ratchet widens only the FETCH).
  ## Preserves the pool's deterministic order and drops nothing else: an entry
  ## is kept iff its (module, name) identity is a required precompute key.
  ##
  ## Both spellings are accepted because the two downstream attribution rules
  ## differ by construction — `scopedIrResultForNode` compares the NORMALIZED
  ## repo-relative module path against the node's module, while
  ## `errclassObservationIndex` compares the raw `sourcePath` against the
  ## domain's raw module path. Accepting both keeps the executed set a strict
  ## superset of what either consumer can attribute: a candidate that would
  ## attach downstream is never dropped here.
  ##
  ## `cwd` is the same repo root the downstream normalizer uses; it is an
  ## explicit input so this slice stays a pure function (see
  ## `normalizeScopeModulePathAt`).
  for ve in entries:
    if ve.entry.sourcePath & "::" & ve.entry.name in requiredKeys:
      result.add(ve)
      continue
    let normalized = normalizeScopeModulePathAt(ve.entry.sourcePath, cwd)
    if normalized.len > 0 and normalized & "::" & ve.entry.name in requiredKeys:
      result.add(ve)

func irResultMapKey*(modulePath, examined: string): string {.
    raises: [], tags: [].} =
  ## Claim-scoped IR-result map key: the examined unit identity
  ## (`module::functionName`), the same spelling the request/slice keys use.
  ## A differential CONTROL result is never stored under this map (it is not a
  ## claim): controls ride their own observation channel, so a wave-faced
  ## defect result and the control result can coexist without a duplicate-key
  ## collision on the shared examined name.
  modulePath & "::" & examined

func isControlCarrierResult*(irResult: IrPipelineResult): bool {.
    raises: [], tags: [].} =
  ## True when the result is a differential CONTROL carrier
  ## (`carrierRole == crControl` stamped by the pipeline wrapper): an
  ## observational solver-level injection guard, never a claim obligation.
  irResult.funcName.len > 0 and irResult.controlCarrier

func controlObservedUnsat(irResult: IrPipelineResult): bool {.
    raises: [], tags: [].} =
  ## True when the claim-scoped result is a differential CONTROL carrier whose
  ## adopted-model obligation the solver observed UNSAT (the control's expected
  ## observation: adopted_model_observation_contract §2.6 criterion 6). A
  ## control SAT is never an observation of this shape; it is indicted at the
  ## engine boundary as a spec-injection failure.
  irResult.funcName.len > 0 and irResult.controlCarrier and irResult.z3Sat and
    irResult.verification.solverStatus == coreSolverTypes.solverUnsat

func controlIndicted(irResult: IrPipelineResult): bool {.
    raises: [], tags: [].} =
  ## True when a differential CONTROL carrier's adopted-model obligation was
  ## observed SAT: the indictment is the spec injection itself, not the
  ## subject (adopted_model_observation_contract §2.6 criterion 6, §4 row 3).
  ## The engine fails the run closed on this fact (never PROVED/PRE_SIEVED).
  irResult.funcName.len > 0 and irResult.controlCarrier and
    irResult.verification.solverStatus == coreSolverTypes.solverSat

proc scopedIrResultForNode*(
    irResultMap: Table[string, IrPipelineResult];
    nodeIdStr: string
): IrPipelineResult {.
    raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Claim-scoped IR-result attribution. A result attaches to a node only
  ## when its modulePath agrees with the node's module: an overlay composite's
  ## evidence is scoped to its subject module, and a kernel registry entry's
  ## evidence to its own module. Without this guard a same-named symbol in any
  ## other module consumes foreign evidence and mints a certificate claiming a
  ## claim that was never made about it.
  ##
  ## The map is examined-keyed (the wave-facing entry name the request names);
  ## a differential CONTROL result is never in this map (it rides the control
  ## observation channel), so the claim half -- including a wave-faced defect
  ## carrier whose `funcName` is the examined symbol and whose `carrierName`
  ## binds the carrier identity -- is the single entry the node sees.
  let nodeModule = parseNodeIdParts(nodeIdStr).modulePath
  let bareFuncName = extractBareFuncName(sorterNodeId(nodeIdStr))
  let key = irResultMapKey(nodeModule, bareFuncName)
  var irResult = irResultMap.getOrDefault(key)
  if irResult.funcName.len == 0:
    return irResult
  let resultModule = normalizeScopeModulePath(irResult.modulePath)
  if resultModule.len == 0 or resultModule != nodeModule:
    return IrPipelineResult()
  irResult

proc stage1CacheCheck*(
    input: sink UnverifiedInput;
    vaultDir: string;
    topologyAnalysis: TopologyAnalysis;
    blockThreshold: float;
    maxRounds: int;
    state: var SorterState;
    summarySnapshot: SummaryCache;
    budget: var ProofBudget;
    ioAxiomCount: int;
    irResultMap: Table[string, IrPipelineResult] = initTable[string, IrPipelineResult](); expectedIdentity: Option[WorkUnitIdentity] = none(WorkUnitIdentity); reuseContext: ReuseVerificationContext = defaultReuseVerificationContext()
): CachedPayload {.raises: [CatchableError, IOEffect], axiomEffect: IOEffect, tags: [RootEffect, TimeEffect, AxiomIOEffect, IOEffect].} =
  ## Stage 1: Cache check — type-directed proof, pre-sieve, UAP request
  ## construction, and summary cache lookup. Returns CachedPayload with
  ## flags indicating whether verification was resolved (type-directed,
  ## pre-sieve block, or cache hit) or whether to proceed to stage 2.
  let nodeId = input.item.nodeId
  let nodeIdStr = input.nodeIdStr
  let matchingReq = input.matchingReq
  let parts = input.parts
  let nodeTf = input.nodeTf

  # Look up isKernel/irHash from runtime axiom registry
  var entryIsKernel = false
  var entryIrHash = ""
  if registryLookup.hasKey(parts.functionName):
    let entry = registryLookup[parts.functionName]
    entryIsKernel = entry.isKernel
    entryIrHash = entry.irHash

  # Synthetic irHash for opaque/tryImpl functions without IR
  if entryIrHash.len == 0:
    entryIrHash = $secureHash(Sha_256, parts.modulePath & "::" & parts.functionName)

  # Stage 1a: Type-directed proof (Phase 0)
  let tdResult = tryTypeDirectedProof(
    nodeIdStr, matchingReq.sourceCode, parts.modulePath, parts.functionName,
    vaultDir, nodeTf
  )
  if tdResult.verified:
    return CachedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: default(UniversalPipelineRequest), nodeTf: "",
      cacheHit: false, blocked: false, verified: true,
      summary: tdResult.summary,
      uapOutput: default(UniversalPipelineResult),
      sieveProbability: 0.0, nestingDepth: 0,
      refactorTrigger: default(RefactorTask), hasRefactorTrigger: false,
      preSieveDecision: psndProceed)

  # Stage 1b: Pre-Sieve Interceptor
  let sieveResult = runPreSieveStage(
    input.item, matchingReq, topologyAnalysis,
    parts.modulePath, parts.functionName,
    blockThreshold = blockThreshold
  )
  let sieveProbability = sieveResult.sieveVerdict.probabilityScore
  let nestingDepth = sieveResult.topoMetric.nestingDepth

  # ── VS-1: the ONE shared admission decision ──────────────────────────
  # stages.decidePreSieveNode encodes the full pre-sieve/blocked rule --
  # deterministic threshold relaxation, the WP4-j C4 fatal-only gate, and
  # the P4 disproof carve-out — and is the SAME rule the parallel worker
  # applies (loop_depth_scheduler stage-5). It is computed once here and
  # recorded on the payload; the driver below re-derives nothing.
  # Claim scoping is the same lookup stage2Budget consumes
  # (scopedIrResultForNode), so the disproof observed here is exactly the
  # one that terminal acts on. Fail-closed: only vsDisproved (the P4
  # finalizer's cvConfirmed promotion) carves out; every demotion
  # (cvSpurious/cvUnresolved, incl. replay disagreement) stays
  # vsInconclusive and keeps the pre-sieve verdict.
  let attemptIR = scopedIrResultForNode(irResultMap, nodeIdStr)
  let preSieveDecision = decidePreSieveNode(
    sieveResult.sieveVerdict, blockThreshold,
    attemptIR.funcName.len > 0,
    attemptIR.verification.status == vsDisproved,
    irControlUnsat = controlObservedUnsat(attemptIR),
    constructedAdmitted = attemptIR.carrierName.isSome)

  if sieveResult.sieveVerdict.blocked:
    ## Stage 1b Pre-Sieve Interceptor — Pre-Sieve Admission Boundary (WP4-j C4).
    ## A block is terminal ONLY when it is a genuine fatal input/symbol fault
    ## (non-Nim file, empty source, non-routine symbol). A block that arises
    ## purely from structural opinion fusion (evaluateTopology/evaluateAst)
    ## must not veto a valid Nim routine: obligation synthesis happens in the
    ## IR pipeline AFTER this gate, so gate-on-obligation is impossible here.
    ## Pattern mismatch on the structural opinion is a strategy failure, not a
    ## candidate failure — the routine is handed downstream for obligation-aware
    ## execution instead of being scraped.
    if preSieveDecision == psndPreSieved:
      # S3: Capture refactoring trigger for genuinely fatal pre-sieved nodes
      let refTask = sieveVerdictToRefactorTask(
        nodeId, parts.modulePath, parts.functionName,
        matchingReq.sourceCode, sieveResult.sieveVerdict)
      return CachedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: default(UniversalPipelineRequest), nodeTf: "",
        cacheHit: false, blocked: true, verified: false,
        summary: default(FunctionVerificationSummary),
        uapOutput: default(UniversalPipelineResult),
        sieveProbability: 0.0, nestingDepth: 0,
        refactorTrigger: refTask, hasRefactorTrigger: true,
        preSieveDecision: preSieveDecision)
    # else: carved out — either the block was opinion-only, or it was fatal
    # but a scoped vsDisproved overrides it (P4 disproof carve-out); the node
    # falls through to obligation synthesis + execution.
    if preSieveDecision == psndProceed:
      logInfo("loop_driver", "[PRE-SIEVE CARVE-OUT] " & parts.functionName &
        " — opinion-fusion block overridden, proceeding to obligation pipeline")

  # Stage 1c: Build UAP request with dependency pre-conditions
  let reqResult = buildUapRequestWithDeps(
    matchingReq, vaultDir, maxRounds, state, summarySnapshot
  )
  if not reqResult.success:
    return CachedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: default(UniversalPipelineRequest), nodeTf: "",
      cacheHit: false, blocked: true, verified: false,
      summary: default(FunctionVerificationSummary),
      uapOutput: default(UniversalPipelineResult),
      sieveProbability: 0.0, nestingDepth: 0,
      refactorTrigger: default(RefactorTask), hasRefactorTrigger: false,
      preSieveDecision: decideBlockedNodeTerminal(
        attemptIR.funcName.len > 0,
        attemptIR.verification.status == vsDisproved,
        controlObservedUnsat(attemptIR)))

  let uapReq = reqResult.uapReq

  # Stage 1d: Summary cache check
  let cacheKey = makeCacheKey(uapReq.modulePath, uapReq.functionName)
  if summarySnapshot.hasKey(cacheKey):
    let cached = summarySnapshot[cacheKey]
    if cached.checksum == nodeTf and summaryReusable(cached, expectedIdentity, reuseContext):
      return CachedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, nodeTf: nodeTf,
        cacheHit: true, blocked: false, verified: true, summary: cached,
        uapOutput: default(UniversalPipelineResult),
        sieveProbability: 0.0, nestingDepth: 0,
        refactorTrigger: default(RefactorTask), hasRefactorTrigger: false,
        preSieveDecision: psndProceed)

  CachedPayload(
    nodeId: nodeId, nodeIdStr: nodeIdStr,
    uapReq: uapReq, nodeTf: nodeTf,
    cacheHit: false, blocked: false, verified: false,
    summary: default(FunctionVerificationSummary),
    uapOutput: default(UniversalPipelineResult),
    sieveProbability: sieveProbability,
    nestingDepth: nestingDepth,
    refactorTrigger: default(RefactorTask), hasRefactorTrigger: false,
    preSieveDecision: preSieveDecision)

proc runLeanVerification(leanSource: string, kernelName: string): bool {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## P4 evidence chain: Obligation binding → Lean kernel acceptance →
  ## Axiom-owned validation (artifact pin, sorry absence, axiom profile,
  ## negative-mutation non-vacuity). `true` is returned only when the full
  ## validation pipeline would emit a LeanEvidence — never on text inference.
  if leanSource.len == 0:
    return false
  if leanSource.contains("sorry"):
    logWarn("loop_driver", "[LEAN SORRY] " & kernelName & ": source contains sorry")
    return false
  let theoremName = extractTheoremName(leanSource)
  # L3 Binding: the artifact's theorem name IS the obligation handle at this
  # integration point (irToLeanModule emits `theorem <fn>_post<N>` or
  # `<fn>`). Binding to the extracted name keeps the artifact↔obligation link
  # one-to-one; validateEvidence re-checks it against the artifact.
  let binding = bindObligation(theoremName, "", leanSource)
  let kernelR = canonicalLeanKernelCheck(leanSource, timeoutMs = 120_000)
  if kernelR.isErr:
    logWarn("loop_driver", "[LEAN ERROR] " & kernelName & ": " & kernelR.error)
    return false
  let kernelReceipt = kernelR.get
  let kernel = LeanKernelResult(
    kernelAccepted: true,
    exitStatus: 0,
    diagnostics: receiptKernelObservation(kernelReceipt),
    diagnosticsHash: sha256Hex(receiptKernelObservation(kernelReceipt))
  )
  if not kernel.kernelAccepted:
    let lines = kernel.diagnostics.splitLines()
    logWarn("loop_driver", "[LEAN ERROR] " & kernelName & ": " &
      lines[0 ..< min(3, lines.len)].join(" | "))
    return false
  let evR = validateEvidence(
      binding, kernel, leanSource,
      axiomTarget = theoremName,
      expectedArtifactHash = sha256Hex(leanSource),
      timeoutMs = 120_000)
  if evR.isErr:
    let reason = evR.error
    let brief = if reason.len > 200: reason[0 ..< 200] & "..." else: reason
    if reason.contains("sorry"):
      logWarn("loop_driver", "[LEAN SORRY IN OUTPUT] " & kernelName & ": " & brief)
    elif reason.contains("negative mutation") or reason.contains("vacuous") or
         reason.contains("trivial"):
      logWarn("loop_driver", "[VACUOUS] " & kernelName & ": " & brief)
    else:
      logWarn("loop_driver", "[LEAN ERROR] " & kernelName & ": " & brief)
    return false
  result = true

proc controlUnsatObservationPayload(
    irResult: IrPipelineResult;
    nodeId: SorterNodeId;
    nodeIdStr: string;
    uapReq: UniversalPipelineRequest;
    nodeTf: string;
    bareFuncName: string;
    irComplexity: float
): BudgetedPayload {.raises: [CatchableError], axiomEffect: IOEffect,
    tags: [RootEffect, TimeEffect, AxiomIOEffect, IOEffect].} =
  ## Differential control carrier observed UNSAT: the adopted-model obligation
  ## holds (the injection guard fired). This is an OBSERVATION terminal, not a
  ## claim obligation: the node is accounted VERIFIED with the control's own
  ## executed solver input bound (the writer records z3Executed + the canonical
  ## certZ3Candidate). It never enters the claim findingEvidence carrier (a
  ## control has no claim witness).
  let leanOk = runLeanVerification(irResult.leanSource, bareFuncName)
  var uapOutput = default(UniversalPipelineResult)
  uapOutput.smtTrack.solverStatus = "unsat"
  uapOutput.translation.smt2 = irResult.smtScript
  uapOutput.smtTrack.verified = true
  uapOutput.leanTrack.verified = leanOk
  uapOutput.provenLayer = if leanOk: plkL4Judge else: plkL1Bmc
  let summary = FunctionVerificationSummary(
    functionName: uapReq.functionName,
    modulePath: uapReq.modulePath,
    preConditions: uapReq.preConditions,
    postConditions: uapReq.postConditions,
    provenLayer: uapOutput.provenLayer,
    checksum: nodeTf,
    complexityClass: buapClassifySourceComplexity(uapReq.sourceCode, uapReq.functionName),
    vacuityProven: false,
    vkdFixed4: ""
  )
  BudgetedPayload(
    nodeId: nodeId, nodeIdStr: nodeIdStr,
    uapReq: uapReq, uapOutput: uapOutput,
    summary: summary, verified: true,
    timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
    obligationVerdict: some(irResult.obligationVerdict),
    evidence: none(CanonicalLeanEvidence),
    verifiedClaim: attachableSolverClaim(irResult.verifiedClaim))

proc stage2IrBaseTerminal(
    irResult: IrPipelineResult;
    nodeId: SorterNodeId;
    nodeIdStr: string;
    uapReq: UniversalPipelineRequest;
    nodeTf: string;
    bareFuncName: string;
    irComplexity: float
): tuple[handled: bool; payload: BudgetedPayload] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [RootEffect, TimeEffect, AxiomIOEffect, IOEffect].} =
  result.handled = false
  if irResult.funcName.len > 0:
    # S2 rev.4: canonical-success terminal branch — FORWARD-ONLY. The typed
    # CanonicalLeanEvidence object is created exactly once inside
    # executeCanonicalVerification (after genuine kernel ACCEPT -> bindReceipt ->
    # KAA), so its EXISTENCE is the verified state. stage2 does not re-derive
    # verified=true from backend/provenance tag patterns here; it propagates
    # the immutable evidence object downstream. Z3 evidence is forwarded only
    # when the pipeline actually ran the solver leg on the same postcondition
    # (irResult.z3Sat + non-empty smtScript); an absent leg stays absent.
    if irResult.evidence.isSome():
      var uapOutput = default(UniversalPipelineResult)
      uapOutput.leanTrack.verified = true
      uapOutput.leanTrack.theoremSource = irResult.evidence.get().cleLeanSource
      if irResult.z3Sat and irResult.smtScript.len > 0:
        uapOutput.translation.smt2 = irResult.smtScript
        uapOutput.smtTrack.solverStatus = "unsat"
        uapOutput.smtTrack.verified = true
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: uapOutput,
        summary: default(FunctionVerificationSummary), verified: true,
        timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: irResult.evidence,
        verifiedClaim: attachableCertificateClaim(irResult.verifiedClaim, irResult.evidence))
      return
    if controlObservedUnsat(irResult):
      result.handled = true
      result.payload = controlUnsatObservationPayload(
        irResult, nodeId, nodeIdStr, uapReq, nodeTf, bareFuncName, irComplexity)
      return
    if irResult.verification.reason == rkNoObligation:
      # Genuinely nothing to prove: no postcondition/property and no semantic
      # obligation. Distinct from "not encodable" (rkNotEncodable) — this is a
      # vacuous-by-contract skip, not a backend inability. Kept out of the
      # bmc_skipped group so VKD telemetry can distinguish "no property exists"
      # from "property exists but encoding failed".
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
        summary: default(FunctionVerificationSummary), verified: false,
        timedOut: false, skipReason: osrNoObligation, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence))
    # P3: Obligation generation verdict — handle non-generated branches.
    # ogrNoApplicableObligation maps to the existing no_obligation path
    # (same semantics as rkNoObligation — proven absence of obligations).
    if irResult.obligationVerdict.kind == ogrNoApplicableObligation:
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
        summary: default(FunctionVerificationSummary), verified: false,
        timedOut: false, skipReason: osrNoObligation, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence))
    # ogrUnsupported / ogrIllFormed — terminal: obligation generator
    # could not produce a verifiable obligation. Use a distinctive
    # skipReason so the main loop maps to orchestrationNotVerifiable.
    # The reason detail is carried in skipDetail for downstream logging.
    if irResult.obligationVerdict.kind in {ogrUnsupported, ogrIllFormed}:
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
        summary: default(FunctionVerificationSummary), verified: false,
        timedOut: false, skipReason: osrObligationTerminal, skipDetail: irResult.obligationVerdict.reason, solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence))
    if irResult.verification.reason in {rkNotEncodable, rkNoProperty, rkUnsupportedTheory}:
      # BMC-skipped: string/float functions — do NOT fall through to legacy UAP
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
        summary: default(FunctionVerificationSummary), verified: false,
        timedOut: false, skipReason: osrBmcSkipped, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence))
    if isUnboundedProved(irResult.verification):
      # Spacer/CHC proved an inductive invariant for a symbolic-bound loop.
      # The solver verdict is evidence at the obligation level, NOT Lean
      # kernel acceptance: the node is SOFT TRUTH. It is reported as
      # orchestrationInductiveValid and its certificate stays a
      # certZ3Candidate (never certGreen, never canonical VKD), so it is
      # never consumed as a verified hard-truth result. CHC loops carry no
      # Lean source, so the empty-source Lean check is a no-op.
      let inductiveChc = irResult.provenance == vpInductiveLoop
      let leanOk = runLeanVerification(irResult.leanSource, bareFuncName)
      var uapOutput = default(UniversalPipelineResult)
      uapOutput.smtTrack.solverStatus = if inductiveChc: "unsat" else: "sat"
      uapOutput.smtTrack.verified = true
      if inductiveChc and irResult.smtScript.len > 0:
        # Bind the real HORN solver input so the honest writer records
        # z3Executed=true instead of a blank-input digest.
        uapOutput.translation.smt2 = irResult.smtScript
      uapOutput.leanTrack.verified = leanOk
      uapOutput.provenLayer =
        if leanOk: plkL4Judge
        elif inductiveChc: plkL2Pdr
        else: plkL1Bmc
      let summary = FunctionVerificationSummary(
        functionName: uapReq.functionName,
        modulePath: uapReq.modulePath,
        preConditions: uapReq.preConditions,
        postConditions: uapReq.postConditions,
        provenLayer: uapOutput.provenLayer,
        checksum: nodeTf,
        complexityClass: buapClassifySourceComplexity(uapReq.sourceCode, uapReq.functionName),
        vacuityProven: false,
        vkdFixed4: ""
      )
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: uapOutput,
        summary: summary, verified: true, inductiveValid: inductiveChc,
        timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence))

proc stage2IrDisproofTerminal(
    irResult: IrPipelineResult;
    nodeId: SorterNodeId;
    nodeIdStr: string;
    uapReq: UniversalPipelineRequest;
    nodeTf: string;
    bareFuncName: string;
    irComplexity: float
): tuple[handled: bool; payload: BudgetedPayload] {.raises: [CatchableError], axiomEffect: IOEffect, tags: [RootEffect, TimeEffect, AxiomIOEffect, IOEffect].} =
  result.handled = false
  if irResult.funcName.len > 0:
    if irResult.verification.status == vsDisproved:
      # P4-promoted disproof (cvConfirmed → vsDisproved, I3 binding) — the
      # claim is REFUTED: the same hard-failure terminal the solver-lane
      # branch below issues, reached through the C20 route where the verdict
      # authority is the P4 witness admission (BMC SAT leaves provenance
      # pkNone, so that branch can no longer see this outcome). Without this
      # terminal a refuted claim silently falls to the legacy UAP path and
      # misclassifies as no-obligation (observed 2026-10-10, base36 C_out
      # spin). Fail-closed direction: only the P4 finalizer's cvConfirmed
      # promotion produces vsDisproved (counterexample_validator.nim) — every
      # demotion (cvSpurious/cvUnresolved, incl. replay disagreement) stays
      # vsInconclusive and keeps the legacy fall-through.
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
        summary: default(FunctionVerificationSummary), verified: false,
        timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence),
        counterExample: irResult.counterExample,
        verifiedClaim: attachableDisproofClaim(irResult.verifiedClaim,
          irResult.counterExample))
      return
    if irResult.provenance == vpZ3Bmc and not irResult.z3Sat:
      # Z3 returned SAT (counterexample found) — hard failure, do not proceed to legacy UAP
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
        summary: default(FunctionVerificationSummary), verified: false,
        timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence))
      return
    if irResult.obligationVerdict.kind == ogrGenerated and
        irResult.verification.solverStatus == solverSat:
      # A generated obligation set whose Z3 verdict is SAT is a deterministic
      # counterexample — a falsified declared contract — not an inconclusive.
      # Fail the node here instead of falling through to the legacy UAP path,
      # which would reclassify a refuted claim (the same misclassification the
      # vsDisproved and BMC-SAT terminals above exist for). Scoped to
      # obligation-bearing results so solver-layer SAT elsewhere is untouched.
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
        summary: default(FunctionVerificationSummary), verified: false,
        timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence))
      return
    if irResult.z3Sat:
      # IR pipeline confirmed Z3 unsat — run Lean verification
      let leanOk = runLeanVerification(irResult.leanSource, bareFuncName)
      var uapOutput = default(UniversalPipelineResult)
      uapOutput.smtTrack.solverStatus = "unsat"
      # Carry the actual Z3 SMT-LIB script forwarded to the solver into the
      # translation evidence so the honest cert writer binds real solver input
      # (solverHasExecuted => z3Executed=true) instead of a blank-input digest.
      uapOutput.translation.smt2 = irResult.smtScript
      uapOutput.smtTrack.verified = true
      uapOutput.leanTrack.verified = leanOk
      uapOutput.provenLayer = if leanOk: plkL4Judge else: plkL1Bmc
      let summary = FunctionVerificationSummary(
        functionName: uapReq.functionName,
        modulePath: uapReq.modulePath,
        preConditions: uapReq.preConditions,
        postConditions: uapReq.postConditions,
        provenLayer: uapOutput.provenLayer,
        checksum: nodeTf,
        complexityClass: buapClassifySourceComplexity(uapReq.sourceCode, uapReq.functionName),
        vacuityProven: false,
        vkdFixed4: ""
      )
      result.handled = true
      result.payload = BudgetedPayload(
        nodeId: nodeId, nodeIdStr: nodeIdStr,
        uapReq: uapReq, uapOutput: uapOutput,
        summary: summary, verified: true,
        timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
        obligationVerdict: some(irResult.obligationVerdict),
        evidence: none(CanonicalLeanEvidence),
        verifiedClaim: attachableSolverClaim(irResult.verifiedClaim))
      return


proc stage2Budget*(
    prev: sink CachedPayload;
    budget: var ProofBudget;
    matchingReq: OrchestrationProofRequest;
    irResultMap: Table[string, IrPipelineResult] = initTable[string, IrPipelineResult]()
): BudgetedPayload {.raises: [CatchableError], axiomEffect: IOEffect, tags: [RootEffect, TimeEffect, AxiomIOEffect, IOEffect].} =
  ## Stage 2: Budget and proof - consume gas, attempt spacer CHC bypass,
  ## run UAP pipeline. Returns BudgetedPayload with verification result
  ## or timeout flag.
  let nodeId = prev.nodeId
  let nodeIdStr = prev.nodeIdStr
  let uapReq = prev.uapReq
  let nodeTf = prev.nodeTf


  # Check IR pipeline results for short-circuit (claim-scoped - module+name,
  # never the bare name alone)
  let bareFuncName = extractBareFuncName(nodeId)
  let irResult = scopedIrResultForNode(irResultMap, nodeIdStr)
  let irComplexity = if irResult.funcName.len > 0: irResult.complexity else: 0.0
  let irBase = stage2IrBaseTerminal(
    irResult, nodeId, nodeIdStr, uapReq, nodeTf, bareFuncName, irComplexity)
  if irBase.handled:
    return irBase.payload
  if controlIndicted(irResult):
    # Differential control carrier SAT: the indictment is the spec injection
    # (fail-closed). No proof claim, no disproof witness, no certificate —
    # the node is an attempt without a proof-level terminal; VDA fails the
    # run closed on the engine-recorded differential (basis SPEC_INJECTION).
    return BudgetedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
      summary: default(FunctionVerificationSummary), verified: false,
      timedOut: false, skipReason: osrNone, skipDetail: "",
      solverMs: 0, complexity: irComplexity,
      obligationVerdict: some(irResult.obligationVerdict),
      evidence: none(CanonicalLeanEvidence))
  let irDisproof = stage2IrDisproofTerminal(
    irResult, nodeId, nodeIdStr, uapReq, nodeTf, bareFuncName, irComplexity)
  if irDisproof.handled:
    return irDisproof.payload

  # Stage 2a: Gas cost computation and per-unit budget check.
  # Each unit's budget is derived from its own complexity signals
  # (topologyScore, sieveProbability, nestingDepth) — independent
  # of the run-global frontier size.  The shared budget is
  # consumed here for aggregate reporting only; verdicts are
  # driven by the per-unit budget.
  let gasResult = computeGasCost(
    matchingReq.topologyScore, prev.sieveProbability, prev.nestingDepth
  )
  let entropySignals = ComplexitySignals(
    topologyScore: float(clamp(matchingReq.topologyScore, 0, 100)) / 100.0,
    sieveProbability: prev.sieveProbability,
    cegarIterations: 0,
    cegarStagnationCount: 0,
    z3RejectionCount: 0,
    synergyGeometricMean: 1.0,
    historicalAvgGas: 0.0
  )
  let entropy = computeComplexityEntropy(entropySignals)
  let unitBudget = initPerUnitBudget(
    matchingReq.topologyScore, entropy, prev.nestingDepth,
    getMonoTime().ticks
  )
  let budgetVerdict = checkBudget(unitBudget)
  if budgetVerdict != pbvContinue:
    # Wall-clock hang-guard only: a fresh per-unit budget cannot be gas-exhausted
    # here (gasRemaining>=1, no consumer), so ADR-0053 R1 forbids a FAILURE verdict.
    # DEBT#580 removed the dead arm that mapped pbvGasExhausted to a FAILURE.
    return BudgetedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
      summary: default(FunctionVerificationSummary), verified: false,
      timedOut: true,
      skipReason: osrNone, skipDetail: "", solverMs: 0, complexity: irComplexity,
      obligationVerdict: if irResult.funcName.len > 0: some(irResult.obligationVerdict) else: none(ObligationVerdictInfo),
      evidence: none(CanonicalLeanEvidence))
  discard consumeGas(budget, gasResult.gasCost)

  # Unified solver timing (spacer + UAP)
  let solverStartMono = getMonoTime().ticks

  # Stage 2b: Spacer CHC bypass
  let spacerResult = trySpacerBypass(uapReq, matchingReq, nodeIdStr, nodeTf)
  if spacerResult.bypassed:
    let solverMs = (getMonoTime().ticks - solverStartMono) div 1_000_000
    return BudgetedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: uapReq, uapOutput: spacerResult.output,
      summary: spacerResult.summary, verified: true,
      timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: solverMs, complexity: irComplexity,
      obligationVerdict: if irResult.funcName.len > 0: some(irResult.obligationVerdict) else: none(ObligationVerdictInfo),
      evidence: none(CanonicalLeanEvidence))

  # Stage 2c: Run UAP pipeline with timeout guard
  let uapOutcome = runUniversalAcceptancePipeline(
    uapReq, createDefaultPipelineDispatch())
  let nodeElapsedMs = (getMonoTime().ticks - solverStartMono) div 1_000_000

  if nodeElapsedMs > nodeWallClockTimeoutMs:
    return BudgetedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
      summary: default(FunctionVerificationSummary), verified: false,
      timedOut: true, skipReason: osrNone, skipDetail: "", solverMs: nodeElapsedMs, complexity: irComplexity,
      obligationVerdict: if irResult.funcName.len > 0: some(irResult.obligationVerdict) else: none(ObligationVerdictInfo),
      evidence: none(CanonicalLeanEvidence))

  case uapOutcome.exitKind
  of pekSuccess:
    let uapOutput = uapOutcome.result
    # P3b: Only Lean kernel ACCEPTANCE (leanTrack.verified) constitutes
    # a proven result. provenLayer reflects solver-layer success only
    # and is NOT kernel acceptance — using it as isProven was the
    # authority-bypassing path that allowed VACUOUS nodes to be
    # counted as verified. Fail-closed: no kernel acceptance → not proven.
    let isProven = uapOutput.leanTrack.verified
    let summary = FunctionVerificationSummary(
      functionName: uapReq.functionName,
      modulePath: uapReq.modulePath,
      preConditions: uapReq.preConditions,
      postConditions: uapReq.postConditions,
      invariant: uapOutput.activeInvariant,
      provenLayer: uapOutput.provenLayer,
      checksum: nodeTf,
      complexityClass: buapClassifySourceComplexity(
        uapReq.sourceCode, uapReq.functionName),
      vacuityProven: uapOutput.leanTrack.vacuityProven,
      vkdFixed4: ""
    )
    BudgetedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: uapReq, uapOutput: uapOutput,
      summary: summary, verified: isProven,
      timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: nodeElapsedMs, complexity: irComplexity,
      obligationVerdict: if irResult.funcName.len > 0: some(irResult.obligationVerdict) else: none(ObligationVerdictInfo),
      evidence: none(CanonicalLeanEvidence))
  of pekFailure:
    BudgetedPayload(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      uapReq: uapReq, uapOutput: default(UniversalPipelineResult),
      summary: default(FunctionVerificationSummary), verified: false,
      timedOut: false, skipReason: osrNone, skipDetail: "", solverMs: nodeElapsedMs, complexity: irComplexity,
      obligationVerdict: if irResult.funcName.len > 0: some(irResult.obligationVerdict) else: none(ObligationVerdictInfo),
      evidence: none(CanonicalLeanEvidence))

proc stage3Proof*(
    prev: sink BudgetedPayload;
    vaultDir: string
  ): ProvenOutput {.raises: [CatchableError], axiomEffect: IOEffect, tags: [RootEffect, TimeEffect, AxiomIOEffect, IOEffect].} =
  ## Stage 3: Build final node report from verified payload.
  ## Certificate writing is deferred to main thread for I/O safety.
  let nodeId = prev.nodeId
  let nodeIdStr = prev.nodeIdStr
  let uapReq = prev.uapReq
  let uapOutput = prev.uapOutput

  if not prev.verified or prev.timedOut:
    return ProvenOutput(
      nodeId: nodeId, nodeIdStr: nodeIdStr,
      report: default(OrchestrationNodeReport),
      summary: default(FunctionVerificationSummary),
      uapOutput: uapOutput,
      verified: false, complexity: prev.complexity,
      certInput: FinalReportCertInput(
        status: orchestrationProofFailed,
        modulePath: "", functionName: "", sourceCode: "",
        kernelVerified: false, smtlib2: "", solverStatus: "failed",
        vacuityProven: false, irHash: "", leanProposition: ""
      ))

  let ovKind = if prev.obligationVerdict.isSome:
                 some(prev.obligationVerdict.get.kind)
               else:
                 none(ObligationGenerationResultKind)
  let reportResult = buildFinalNodeReport(nodeId, uapReq, uapOutput, ovKind, prev.evidence,
    inductiveValid = prev.inductiveValid, counterExample = prev.counterExample,
    verifiedClaim = prev.verifiedClaim)
  var finalReport = reportResult.report
  finalReport.complexity = prev.complexity

  # P3b: the stage-3 status enters the success path so the node report and
  # its candidate certificate are recorded and the promotion classification
  # runs. orchestrationInductiveValid (CHC/Spacer soft truth) is preserved
  # as such; only certGreen promotion can label a node VERIFIED downstream.
  let isSuccess = finalReport.status in {orchestrationVerified, orchestrationInductiveValid}

  var ctx = ProvenOutput(
    nodeId: nodeId, nodeIdStr: nodeIdStr,
    report: finalReport,
    summary: prev.summary,
    uapOutput: uapOutput,
    verified: isSuccess, complexity: prev.complexity,
    certInput: reportResult.certInput
  )
  result = move(ctx)

proc verifyInfrastructure*(): bool {.axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Pre-flight: probe actual Z3 solver execution (not just version check)
  if getEnv("AXIOM_SKIP_SOLVER_CHECK") == "1":
    return true
  logInfo("loop_driver", "Axiom Pre-flight: Probing verification sandbox...")

  # 1. Z3 actual query probe via temp file + execCmdEx
  let z3TmpIn = getTempDir() / "axiom_z3_probe.smt2"
  writeFile(z3TmpIn, "(assert true)\n(check-sat)\n")
  let z3Result = execCmdWithTimeout("z3 " & z3TmpIn, timeoutMs = 30_000)
  safeRemoveFile(z3TmpIn)
  let z3Out = z3Result[0]
  let z3Code = z3Result[1]
  if z3Code != 0 or not z3Out.contains("sat"):
    logError("loop_driver", "CRITICAL: Z3 solver dysfunctional")
    return false

  logInfo("loop_driver", "Axiom Pre-flight: Sandbox probe successful")
  true

proc cachedReuseReport(
  nodeId: SorterNodeId;
  nodeTf: string;
  summary: FunctionVerificationSummary;
  workUnitIdentities: Table[string, WorkUnitIdentity];
  reuseContext: ReuseVerificationContext
): Option[OrchestrationNodeReport] {.raises: [].} =
  let nodeIdStr = sorterNodeIdString(nodeId)
  if not workUnitIdentities.hasKey(nodeIdStr):
    return none(OrchestrationNodeReport)
  let reuseRecord = summaryReuseRecord(
    summary, nodeTf, workUnitIdentities.getOrDefault(nodeIdStr), reuseContext)
  some(OrchestrationNodeReport(
    nodeId: nodeId,
    status: orchestrationProofFailed,
    cacheHit: true,
    subjectFingerprint: nodeTf,
    reuseRecord: reuseRecord,
    evidenceLogJson: "CACHE-HIT: full work-unit identity + certificate artifact"
  ))

proc summaryWithCertificateArtifact(
  summary: FunctionVerificationSummary;
  writtenCertPath: string;
  wroteOk: bool;
  workUnitIdentities: Table[string, WorkUnitIdentity];
  nodeIdStr: string
): FunctionVerificationSummary {.raises: [CatchableError], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  result = summary
  if not wroteOk:
    return
  result.artifactRef = writtenCertPath
  try:
    let certBytes = readFile(writtenCertPath)
    result.contentDigest = sha256Hex(certBytes)
    let evidence = certificateArtifactEvidence(parseJson(certBytes))
    result.recordedStatus =
      if evidence.verified: "verified" else: evidence.status
    result.leanCompilerVerified = evidence.leanCompilerVerified
    result.artifactVerified = evidence.verified
  except CatchableError:
    result.artifactVerified = false
    result.leanCompilerVerified = false
  if workUnitIdentities.hasKey(nodeIdStr):
    let wi = workUnitIdentities.getOrDefault(nodeIdStr)
    result.workUnitFingerprint = string(wi.fingerprint)
    result.sourceClosureDigest = string(wi.sourceClosureDigest)
    result.toolchainDigest = string(wi.toolchainDigest)
    result.contractDigest = string(wi.contractDigest)
    result.workUnitExecutionConfigDigest = string(wi.executionConfigDigest)

type
  BatchRunConfig = object
    vaultDir: string
    topologyAnalysis: TopologyAnalysis
    maxRounds: int
    progressSink: BatchUapProgressSink
    workUnitIdentities: Table[string, WorkUnitIdentity]
    reuseContext: ReuseVerificationContext
    onWritten: CertificateWriteObserver
    fresh: bool
    certDir: string
    sourceRoot: string
    totalRequests: int

  BatchRunState = object
    irResultMap: Table[string, IrPipelineResult]
    irPipelineFailures: seq[string]
    differential: string
    controlIndicted: bool   ## a differential CONTROL carrier was SAT (spec injection)
    ogrGeneratedCount: int
    ogrAttemptedCount: int
    ogrTargetsWithObligations: int
    ogrEligibleTargets: int
    promoVerifiedCount: int
    promoNoObligationCount: int
    promoUnverifiableCount: int
    promoFailedCount: int
    nodePromoStatus: OrchestrationNodeStatus
    state: SorterState
    report: OrchestrationReport
    persistFailures: seq[string]
    collectedRefactorTasks: seq[RefactorTask]
    budget: ProofBudget
    uapResults: Table[string, UniversalPipelineResult]
    blockThreshold: float
    tfSourceCache: Table[string, string]
    tfMemo: Table[string, string]
    circuitBreakerThreshold: int
    leanstralFailureStreak: int
    circuitBroken: bool
    timingLog: AxiomTimingLog
    ioAxiomCount: int
    workerCount: int

  SequencedStage1Result = object
    proceed: bool
    stopDepth: bool
    hasCached: bool
    cached: ref CachedPayload
    attemptIR: IrPipelineResult
    matchingReq: OrchestrationProofRequest
    parts: NodeIdParts
    nodeTf: string

  SequentialItemOutcome = enum
    sioContinue
    sioStopDepth

proc populateIrPipeline(
    requests: seq[OrchestrationProofRequest];
    preComputedIrResults: seq[IrPipelineResult];
    preComputedIrProvided: bool;
    sharedIrMemoCache: Table[string, IrPipelineResult];
    skipIrPipeline: bool;
    kernelTotal: int;
    targetVkd: string
): tuple[irResultMap: Table[string, IrPipelineResult];
          irPipelineFailures: seq[string];
          differential: string] =
  var irResultMap = initTable[string, IrPipelineResult]()
  var differential = ""
  ## IR pipeline failures collected during candidate selection; folded into the
  ## deterministic outcome state (promoFailedCount + persistFailures) below so
  ## they can never be swallowed as an unobserved integrity-breach log line.
  var irPipelineFailures: seq[string] = @[]
  if not useLegacyUap:
    if skipIrPipeline:
      logInfo("loop_driver", "batch-uap: IR pipeline skipped (parallel background path)")
    elif preComputedIrProvided or preComputedIrResults.len > 0:
      ## Provided-state branch. `preComputedIrProvided` distinguishes "scope
      ## supplied and empty" (Some(@[]) to execute zero units, terminal) from
      ## "no scope supplied" (None to wide selection below); a non-empty seq
      ## from a legacy caller implies supplied. Falling through on an empty
      ## supplied scope would re-run the entire pool the upper layer sliced
      ## away.
      logInfo("loop_driver", "batch-uap: IR pipeline \u{2014} using " & $preComputedIrResults.len & " pre-computed results (parallel path)")
      let irResults = preComputedIrResults
      for irResult in irResults:
        if isControlCarrierResult(irResult):
          # differential control: observation channel, never a claim map entry
          if controlIndicted(irResult):
            differential = "control-sat"
          elif controlObservedUnsat(irResult) and differential.len == 0:
            differential = "control-unsat"
          continue
        if irResult.funcName.len > 0:
          let mapKey = irResultMapKey(
            normalizeScopeModulePath(irResult.modulePath), irResult.funcName)
          if mapKey in irResultMap:
            logWarn("loop_driver", "Duplicate IR result key (skipping): " & mapKey)
          else:
            irResultMap[mapKey] = irResult
      let irBatch = irResults.toCertificateBatch()
      for cert in irBatch.certificates:
        if cert.status == psSkip:
          logInfo("loop_driver", "IR pipeline skip: " & cert.functionName &
            " status=psSkip provenance=" & cert.provenance &
            " (expected \u{2014} type not BMC-representable or loop bound unresolved)")
        elif cert.status != psPass:
          logError("loop_driver", "IR pipeline FAIL: " & cert.functionName &
            " status=" & $cert.status & " provenance=" & cert.provenance)
      logInfo("loop_driver", "batch-uap: IR pipeline completed \u{2014} " & irBatch.formatSummary())
    else:
      var targetEntries = selectProofCandidates(requests.len, kernelTotal, targetVkd)
      prepareIrEntryBindings(targetEntries)
      logInfo("loop_driver", "batch-uap: IR pipeline \u{2014} processing " & $targetEntries.len &
        "/" & $runtimeAxiomRegistry.len & " registry entries (limit=" & $requests.len &
        ", sharedCacheKeys=" & $sharedIrMemoCache.len & ")")
      # Seed the CAS-keyed memo cache with the same-run shared results so IR
      # already computed earlier in THIS run (identical inlined funcDef) is
      # reused instead of recomputed. Same-run deterministic-derivation memo
      # only -- not persistent, not cross-invocation, not a truth authority.
      var irMemoCache = sharedIrMemoCache
      let irResults = runIrPipelinesFor(targetEntries, irMemoCache)
      let irBatch = irResults.toCertificateBatch()
      for cert in irBatch.certificates:
        if cert.status == psSkip:
          logInfo("loop_driver", "IR pipeline skip: " & cert.functionName &
            " status=psSkip provenance=" & cert.provenance &
            " (expected \u{2014} type not BMC-representable or loop bound unresolved)")
        elif cert.status != psPass:
          logError("loop_driver", "IR pipeline FAIL: " & cert.functionName &
            " status=" & $cert.status & " provenance=" & cert.provenance)
      logInfo("loop_driver", "batch-uap: IR pipeline completed \u{2014} " & irBatch.formatSummary())
      ## IR pipeline failures are folded into the promotion classification as
      ## psFail/persist-eligible failures rather than swallowed by a log-only
      ## stub. The symbolic status is already produced by toProofCertificate
      ## (r.success == false -> psFail/psError); this records the failed kernels
      ## explicitly so they surface in the state mesh, never as an unobserved
      ## "Integrity Breach" log line.
      for idx in 0 ..< targetEntries.len:
        if idx < irResults.len:
          let irResult = irResults[idx]
          if not irResult.success:
            irPipelineFailures.add(targetEntries[idx].entry.name)
            logError("loop_driver", "IR pipeline FAILED for kernel: " & targetEntries[idx].entry.name &
              " \u{2014} recorded as verification failure (status=" & $irResult.verification.status & ")")
      for idx in 0 ..< irResults.len:
        if isControlCarrierResult(irResults[idx]):
          if controlIndicted(irResults[idx]):
            differential = "control-sat"
          elif controlObservedUnsat(irResults[idx]) and differential.len == 0:
            differential = "control-unsat"
      for idx in 0 ..< targetEntries.len:
        if idx < irResults.len and irResults[idx].success and
            not isControlCarrierResult(irResults[idx]):
          let mapKey = irResultMapKey(
            normalizeScopeModulePath(targetEntries[idx].entry.sourcePath),
            targetEntries[idx].entry.name)
          if mapKey in irResultMap:
            logWarn("loop_driver", "Duplicate IR result key (skipping): " & mapKey)
          else:
            irResultMap[mapKey] = irResults[idx]
  else:
    logInfo("loop_driver", "batch-uap: using LEGACY path (--legacy-uap)")
  result = (irResultMap, irPipelineFailures, differential)

proc initBatchRunState(
    initialState: SorterState;
    requests: seq[OrchestrationProofRequest];
    stallCount: int;
    fresh: bool;
    reuseContext: ReuseVerificationContext;
    preHydratedRows: seq[OrchestrationNodeReport];
    irResultMap: Table[string, IrPipelineResult];
    irPipelineFailures: seq[string];
    differential: string = ""
): BatchRunState =
  result = BatchRunState()
  result.irResultMap = irResultMap
  result.irPipelineFailures = irPipelineFailures
  result.differential = differential
  result.controlIndicted = differential == "control-sat"

  # -- P6: OGR/PAR runtime counter aggregation --
  # Walk irResultMap once to compute additive counters.
  # These are recorded in report.executionStats for JSON output.
  result.ogrGeneratedCount = 0
  result.ogrAttemptedCount = 0
  result.ogrTargetsWithObligations = 0
  result.ogrEligibleTargets = irResultMap.len
  for irResult in irResultMap.values:
    if irResult.obligationVerdict.kind == ogrGenerated:
      inc result.ogrTargetsWithObligations
      result.ogrGeneratedCount += irResult.obligationVerdict.obligationCount

  result.promoVerifiedCount = 0
  result.promoNoObligationCount = 0
  result.promoUnverifiableCount = 0
  result.promoFailedCount = 0
  result.nodePromoStatus = orchestrationVerified
  ## IR pipeline failures are verification failures in the state mesh: fold them
  ## into the failed classification and the aggregate node status so a swallowed
  ## IR failure can never present as orchestrationVerified. This is the single
  ## place IR-level failures enter the deterministic outcome state.
  for failedKernel in irPipelineFailures:
    inc result.promoFailedCount
    result.nodePromoStatus = orchestrationProofFailed

  result.state = initialState
  result.report = OrchestrationReport()
  # workunit_fingerprint_cas_contract section 2.5 Phase 1b (#697): pre-frontier vault hydration rows are
  # primed observations (the same mechanism the certificate-hydration pre-pass
  # uses). They carry the REUSED basis the accounting reducer must see and are
  # excluded from the depth node limit by the primedReportCount snapshot below.
  # Fresh mode never primes them (no prior result may satisfy a unit), and a row
  # without a complete verified reuse basis recorded under this run's context is
  # never primeable (fail-closed; no speculative reuse).
  if not fresh:
    for row in preHydratedRows:
      if not hasVerifiedReuseBasis(row):
        continue
      if row.reuseRecord.executionBundleFingerprint !=
          reuseContext.executionBundleFingerprint or
          row.reuseRecord.executionConfigDigest != reuseContext.executionConfigDigest or
          row.reuseRecord.toolchainIdentity != reuseContext.toolchainIdentity or
          row.reuseRecord.validatedAtEpoch != reuseContext.currentEpoch:
        continue
      result.report.nodeReports.add(row)
      inc result.report.executionStats.cacheHitCount
  result.persistFailures = @[]  ## R8: promotable-cert promotion failures (persist FAIL accumulator)
  ## IR pipeline failures are verification failures of their own kernel units,
  ## NOT persist failures: R8's persist leg covers a VERIFIED node whose
  ## certificate write/canonical promotion failed -- an IR-failed kernel produced
  ## no verified node and no promotable certificate, so there is nothing whose
  ## persistence failed. Folding them here reclassified unrelated units'
  ## verification failures onto the persist axis (persistFailed=true, exit 2
  ## INTERNAL_ERROR) and contaminated every other claim's run outcome. They stay
  ## surfaced on the verification axis: promoFailedCount/promotionClassifications
  ## above, the IR batch summary, ERROR logs, and report.irPipelineFailures
  ## (wired by the engine from BatchUapReport.irPipelineFailures).
  result.collectedRefactorTasks = @[]
  result.budget = initProofBudget()
  result.uapResults = initTable[string, UniversalPipelineResult]()
  result.blockThreshold = computeRelaxedThreshold(stallCount)

  # Transitive source cache for deterministic dependency-aware memoization.
  # Seed with the request table; dependency sources are read on demand and
  # cached across all nodes in this batch.
  result.tfSourceCache = initTable[string, string]()
  for r in requests:
    result.tfSourceCache[sorterNodeIdString(r.nodeId)] = computeStableSourceFingerprint(r.sourceCode)
  result.tfMemo = initTable[string, string]()

  # Circuit Breaker: Leanstral supply chain collapse detection
  # Bounded step function: deterministic thresholds by batch size
  result.circuitBreakerThreshold = if requests.len <= 4: 2
                                    elif requests.len <= 20: 5
                                    else: 10
  result.leanstralFailureStreak = 0
  result.circuitBroken = false

  # AGENT-D: Deterministic scheduler timing instrumentation
  result.timingLog = initTimingLog()

  # Load I/O axiom table once at pipeline initialization
  let ioAxiomTable = loadIoAxiomTable()
  result.ioAxiomCount = ioAxiomTable.len

  # Phase 2: AXIOM_PROVE_WORKERS env var controls parallelism (default 1)
  var workerCount = 1
  let workersEnv = getEnv("AXIOM_PROVE_WORKERS", "1")
  let parsedWorkers = safeParseInt(workersEnv)
  if parsedWorkers.isErr():
    workerCount = 1
  else:
    workerCount = parsedWorkers.get()
  if workerCount < 1:
    workerCount = 1
  # Size the Z3 pool to the actual parallelism before the depth loop: each
  # worker thread leases a distinct z3 process per query (z3_pool lease), so
  # a pool smaller than the thread count would serialize every thread onto
  # one z3 pipe.
  z3EnsurePersistentPool(workerCount)
  result.workerCount = workerCount

proc primeAndPlan(
    run: var BatchRunState;
    requests: seq[OrchestrationProofRequest];
    vaultDir: string;
    progressSink: BatchUapProgressSink;
    fresh: bool;
    certDir: string;
    sourceRoot: string;
    workUnitIdentities: Table[string, WorkUnitIdentity];
    reuseContext: ReuseVerificationContext
): tuple[depthPlan: DepthPlan;
          requestMap: Table[SorterNodeId, OrchestrationProofRequest];
          effectiveNodeLimit: int;
          primedReportCount: int] =
  # Step 1: Incremental verification -- skip already-proven nodes
  if fresh:
    ## Fresh mode: no earlier proof result may satisfy a candidate. The global
    ## memo is process-scoped (clear it), and vault fingerprint priming is
    ## skipped entirely -- no stored vault record is hydrated into the cache.
    summaryCache.clear()
    logInfo("loop_driver", "[fresh] global summary cache cleared; vault fingerprint priming skipped \u{2014} stored results cannot satisfy a unit")
  else:
    logInfo("loop_driver", "priming fingerprint cache (" & $requests.len & " nodes)...")
    ## R7 determinism: the "ready" line carries no wall-clock timing; priming
    ## duration is captured in executionStats/JSON only.
    primeTransitiveFingerprintCache(run.state, run.report, requests, vaultDir, nil)
    logInfo("loop_driver", "fingerprint cache ready")

  # Step 2: Build work plan from topological sort
  let plan = buildSorterPlan(run.state)

  # Step 2b: Content-Addressed Certificate Hydration Pre-Pass
  # Delegated to certificate_hydration_runner to keep this module under the
  # 500-line limit.
  runCertificateHydrationPrePass(run.state, plan, requests, run.report, progressSink, fresh, certDir, sourceRoot, workUnitIdentities, reuseContext)

  # Step 3: Process by dependency depth (topological order)
  let effectiveNodeLimit = requests.len
  ## D1 fix: snapshot primed count so depth-loop limit counts only NEW reports.
  ## primeTransitiveFingerprintCache + runCertificateHydrationPrePass add reports
  ## to report.nodeReports before this loop; those must not count toward the limit.
  let primedReportCount = run.report.nodeReports.len
  logInfo("loop_driver", "verifying " & $effectiveNodeLimit & " nodes (primed=" & $primedReportCount & ")...")

  # W3-D: Build immutable depth plan via loop_topology
  let depthPlan = buildDepthPlan(plan.workItems, primedReportCount, effectiveNodeLimit)

  # Build request lookup table for O(1) access across all depths
  let requestMap = buildRequestMap(requests)
  result = (depthPlan, requestMap, effectiveNodeLimit, primedReportCount)

proc runSequentialStage1(
    run: var BatchRunState;
    cfg: BatchRunConfig;
    item: SorterWorkItem;
    nodeIdStr: string;
    verifiedIds: HashSet[string];
    effectiveNodeLimit: int;
    primedReportCount: int;
    requestMap: Table[SorterNodeId, OrchestrationProofRequest]
): SequencedStage1Result =
  result = SequencedStage1Result(proceed: false, stopDepth: false,
    hasCached: false, cached: nil)
  # Check if already verified by cache -- O(1) lookup
  if string(item.nodeId) in verifiedIds:
    inc run.report.executionStats.cacheHitCount
    return

  # Node limit: count only NEW reports (total - primed).
  if effectiveNodeLimit > 0 and (run.report.nodeReports.len - primedReportCount) >= effectiveNodeLimit:
    result.stopDepth = true
    return

  # Find matching request
  let (matchingReq, found) = findMatchingRequest(item.nodeId, requestMap)
  if not found:
    return

  # Parse node ID parts
  let parts = parseNodeIdParts(nodeIdStr)

  # Compute transitive fingerprint once
  let nodeTf = computeTransitiveFingerprintWithCaches(
    run.state, nodeIdStr, run.tfSourceCache, run.tfMemo, engineSalt="")

  # -- Typestate pipeline: Stage 1 (Cache Check) --
  var unverified = UnverifiedInput(
    item: item, nodeIdStr: nodeIdStr,
    matchingReq: matchingReq, parts: parts, nodeTf: nodeTf)
  var cached = stage1CacheCheck(move(unverified), cfg.vaultDir, cfg.topologyAnalysis, run.blockThreshold, cfg.maxRounds, run.state, summaryCache, run.budget, run.ioAxiomCount, run.irResultMap,
    expectedIdentity = (if cfg.workUnitIdentities.hasKey(nodeIdStr): some(cfg.workUnitIdentities.getOrDefault(nodeIdStr)) else: none(WorkUnitIdentity)),
    reuseContext = cfg.reuseContext)

  # -- P6: obligation attempt accounting --
  # A node counts as attempted when its generated obligations are
  # dispatched toward a proof-resolution path IN THIS RUN: type-directed
  # arithmetic proofs, stage-2 CHC/lean attempts, and replay of a
  # persisted verdict (cache-hit) all resolve obligations with
  # evidence. Nodes terminated by the shared admission rule as PRE-SIEVED
  # are excluded -- they are classified unverifiable without dispatching
  # their obligations. Placing the count before all early exits keeps
  # OGR/PAR stable regardless of cache warmth (deterministic metrics,
  # not just deterministic logs).
  # Attribution is decided once and shared: the P6 attempt accounting
  # and the stage-1 termination gate below both key off the SAME
  # decision stage1CacheCheck recorded on the payload (VS-1 shared
  # rule), and the parallel aggregation mirrors exactly this predicate.
  let attemptIR = scopedIrResultForNode(run.irResultMap, nodeIdStr)
  let preSieveDecision = cached.preSieveDecision

  # A carved-out node reaches the disproof terminal, so its generated
  # obligations ARE attempted: the P6 accounting counts them (the
  # `not cached.blocked` guard predates the carve-out and silently
  # dropped them).
  if preSieveAttemptsObligations(preSieveDecision):
    if attemptIR.funcName.len > 0 and
        attemptIR.obligationVerdict.kind == ogrGenerated:
      run.ogrAttemptedCount += attemptIR.obligationVerdict.obligationCount

  # Handle stage 1 early exits
  if cached.verified and cached.cacheHit:
    # Summary cache hit -- only reachable with a full identity + concrete
    # certificate artifact (stage1CacheCheck fails closed otherwise).
    run.uapResults[nodeIdStr] = buildCachedResult(nodeTf,
      cached.summary, nodeIdStr)
    inc run.report.executionStats.cacheHitCount
    inc run.report.executionStats.solverInvocationCount
    let reuseReport = cachedReuseReport(item.nodeId, nodeTf, cached.summary, cfg.workUnitIdentities, cfg.reuseContext)
    if reuseReport.isSome:
      run.report.nodeReports.add(reuseReport.get())
    if cfg.progressSink != nil:
      cfg.progressSink(nodeIdStr, "CACHE-HIT")
    return

  if cached.verified and not (attemptIR.funcName.len > 0 and
      attemptIR.obligationVerdict.kind == ogrGenerated):
    # Type-directed proof succeeded -- arithmetic proof, not z3/lean tier.
    # P3b: No Lean kernel acceptance evidence -> fail-closed.
    # This is a candidate proof, not orchestrationVerified.
    # A type-directed result alone never terminates an obligation-
    # bearing node: the stage-1a self-equivalence query is contract-
    # blind (the declared post is not part of the query), so its
    # verdict cannot adjudicate a declared contract. Obligation-bearing
    # nodes fall through to stage-2Budget, which adjudicates from the
    # IR obligation evidence and never reads this cached.verified.
    run.report.nodeReports.add(OrchestrationNodeReport(
      nodeId: item.nodeId,
      status: orchestrationProofFailed,
      evidenceLogJson: "TYPE-DIRECTED (candidate only, no kernel acceptance): arithmetic proof",
      assuranceTier: "unknown",
      tierResolution: "unavailable"
    ))
    run.report.executionStats.solverInvocationCount += 1
    if cfg.progressSink != nil:
      cfg.progressSink(nodeIdStr, "TYPE-DIRECTED-CANDIDATE")
    logInfo("loop_driver", "  [" & $run.report.nodeReports.len &
      "/" & $cfg.totalRequests & "] " & nodeIdStr & " \u{2014} candidate (no kernel acceptance)")
    return

  if preSieveDecision == psndControlTerminal:
    # Differential control carrier: the adopted-model obligation was observed
    # UNSAT. The control carries no rankable claim obligation and must not
    # fall into the fatal pre-sieve verdict (the synthetic carrier name is
    # absent from the subject source). It therefore reaches the same
    # observation terminal stage2 would produce for an admitted node; the
    # control's own executed solver input is bound and the node is accounted
    # as the control observation it is (separate from the claim row).
    run.report.nodeReports.add(OrchestrationNodeReport(
      nodeId: item.nodeId,
      status: orchestrationVerified,
      evidenceLogJson: "CONTROL-OBSERVED-UNSAT",
      assuranceTier: "z3-verified",
      tierResolution: "resolved"
    ))
    if cfg.progressSink != nil:
      cfg.progressSink(nodeIdStr, "CONTROL-OBSERVED-UNSAT")
    logInfo("loop_driver", "  [" & $run.report.nodeReports.len &
      "/" & $cfg.totalRequests & "] " & nodeIdStr &
      " \u2014 control observed UNSAT")
    return

  if preSieveDecision == psndPreSieved:
    # Shared-rule terminal: fatal pre-sieve block (or UAP request build
    # failure) with no scoped disproof -- VS-1 keeps this gate and the
    # P6 accounting above keyed to the ONE recorded decision, and the
    # parallel worker applies the identical rule at its stage-5.
    run.report.nodeReports.add(OrchestrationNodeReport(
      nodeId: item.nodeId,
      status: orchestrationPreSievedUnverifiable,
      evidenceLogJson: "PRE-SIEVED",
      assuranceTier: "unknown",
      tierResolution: "unavailable"
    ))
    # S3: Collect refactoring triggers from PRE-SIEVED nodes
    if cached.hasRefactorTrigger:
      run.collectedRefactorTasks.add(cached.refactorTrigger)
    if cfg.progressSink != nil:
      cfg.progressSink(nodeIdStr, "PRE-SIEVED")
    logInfo("loop_driver", "  [" & $run.report.nodeReports.len &
      "/" & $cfg.totalRequests & "] " & nodeIdStr & " \u{2014} pre-sieved")
    return

  result.proceed = true
  result.hasCached = true
  result.cached = new(CachedPayload)
  result.cached[] = cached
  result.attemptIR = attemptIR
  result.matchingReq = matchingReq
  result.parts = parts
  result.nodeTf = nodeTf

proc persistProvenCertificate(
    run: var BatchRunState;
    cfg: BatchRunConfig;
    nodeIdStr: string;
    proven: ProvenOutput;
    attemptIR: IrPipelineResult
): FunctionVerificationSummary =
  result = proven.summary
  if proven.certInput.status in {orchestrationVerified, orchestrationInductiveValid}:
    let certDir = cfg.vaultDir
    var certLogLines: seq[string] = @[]
    let irHash = sha256Hex(proven.certInput.modulePath & proven.certInput.functionName & proven.certInput.sourceCode)
    let wroteOk = writeCertificateFromUapResult(
      certDir,
      proven.certInput.modulePath,
      proven.certInput.functionName,
      proven.certInput.sourceCode,
      proven.certInput.kernelVerified,
      proven.certInput.smtlib2,
      proven.certInput.solverStatus,
      certLogLines,
      proven.certInput.vacuityProven,
      irHash = irHash,
      leanProposition = proven.certInput.leanProposition,
      negativeTestResult = false,
      verifiedClaim = proven.certInput.verifiedClaim,
      semanticProfileId = (if proven.certInput.verifiedClaim.isSome:
        proven.certInput.verifiedClaim.get().semanticProfileId else: ""),
      obligationVerdict = proven.certInput.obligationVerdict,
      evidence = proven.certInput.evidence,
      counterExample = proven.certInput.counterExample,
      onWritten = cfg.onWritten,
      workUnitIdentity = (if cfg.workUnitIdentities.hasKey(nodeIdStr): some(cfg.workUnitIdentities.getOrDefault(nodeIdStr)) else: none(WorkUnitIdentity))
    )
    # Vault path (#1731): composite vault key of (irHash, modulePath, functionName).
    let writtenCertPath = certDir / (certificateVaultKeyForTarget(
      irHash, proven.certInput.modulePath, proven.certInput.functionName) & ".json")
    result = summaryWithCertificateArtifact(result, writtenCertPath, wroteOk, cfg.workUnitIdentities, nodeIdStr)
    if not wroteOk:
      # R8 persist leg: the verified node produced NO durable certificate
      # artifact (journalled cert write failed). This is a persist FAIL --
      # the old best-effort `discard` is forbidden; the in-memory verdict
      # alone does not constitute persistence.
      run.persistFailures.add(nodeIdStr & ": certificate write failed for " & writtenCertPath)
      logError("loop_driver", "PERSIST FAIL: " & nodeIdStr &
        " \u{2014} verified but certificate not written to " & certDir &
        (if certLogLines.len > 0: " (writer: " & certLogLines.join("; ") & ")" else: ""))
    else:
      # R8 persist leg: a promotable v3 cert written in this run MUST be
      # promoted to the runtime canonical vault (data/trusted/certificates/).
      # Promotion failure on a promotion-eligible cert is a persist FAIL
      # surfaced in the batch report -> prove report/exit -- never silently
      # swallowed. A genuinely unverifiable node (no promotable cert)
      # stays a verification failure, NOT a persist failure.
      let candidatePath = writtenCertPath
      var certStatus = ""
      var certNode: JsonNode = nil
      try:
        let content = readFile(candidatePath)
        certNode = parseJson(content)
        if certNode.kind == JObject:
          certStatus = certNode{"status"}.getStr("")
      except CatchableError:
        certStatus = ""
        certNode = nil
      if certNode.isNil or certNode.kind != JObject:
        # Malformed: written but unreadable or not a JSON object -> FAIL
        # (fail-closed -- structurally malformed candidates are a
        # genuine persistence failure, not a classification issue).
        run.persistFailures.add(nodeIdStr & ": certificate written but unreadable at " & candidatePath & " \u{2014} canonical promotion not attempted")
        logError("loop_driver", "PERSIST FAIL: " & nodeIdStr &
          " \u{2014} certificate written but unreadable at " & candidatePath)
        inc run.promoFailedCount
        run.nodePromoStatus = orchestrationProofFailed
      elif certStatus == "certNoObligation":
        # Explicitly classified as noObligation -- not a failure.
        # certNoObligation means the symbol has no verification
        # obligation; it is in the kernel scope but has no evidence
        # to promote. Promotion eligibility is not kernel scope membership.
        logInfo("loop_driver", "node " & nodeIdStr &
          " \u{2014} certNoObligation; no obligation, not a persist failure")
        inc run.promoNoObligationCount
        run.nodePromoStatus = orchestrationNoObligation
      elif not hasSemanticEvidence(certNode):
        # No semantic evidence (no Z3 passed, no Lean verified) --
        # unverifiable/unsupported. NOT a persist failure -- the
        # symbol has nothing to prove, but that is not a structural
        # failure of the pipeline.
        logInfo("loop_driver", "node " & nodeIdStr &
          " \u{2014} no semantic evidence; unverifiable/unsupported; cert retained, not a persist failure")
        inc run.promoUnverifiableCount
        run.nodePromoStatus = orchestrationNotVerifiable
      elif certStatus == "certZ3Candidate" and
          attemptIR.provenance == vpInductiveLoop:
        # Canonical CHC/Spacer inductive evidence: the Z3-only
        # candidate certificate is retained but NOT promoted. The node
        # keeps its honest soft-truth label instead of being flattened
        # to not_verifiable; canonical VKD admission (certGreen-gated)
        # stays closed.
        logInfo("loop_driver", "node " & nodeIdStr &
          " - certZ3Candidate (CHC inductive) retained as soft truth; not promoted")
        inc run.promoUnverifiableCount
        run.nodePromoStatus = orchestrationInductiveValid
      elif isPromotionAllowedStatus(certStatus):
        # Evidence-ready and status promotion-eligible -> promote.
        let promoRes = promoteToCanonical(candidatePath, candidateRoot = certDir)
        if promoRes.isErr:
          run.persistFailures.add(nodeIdStr & ": canonical promotion failed for " & candidatePath & ": " & promoRes.error)
          logError("loop_driver", "PERSIST FAIL: " & nodeIdStr & " \u{2014} " & promoRes.error)
          inc run.promoFailedCount
          run.nodePromoStatus = orchestrationProofFailed
        else:
          logInfo("loop_driver", "node " & nodeIdStr &
            " \u{2014} promoted to canonical")
          inc run.promoVerifiedCount
          run.nodePromoStatus = orchestrationVerified
      else:
        # Has evidence but status not promotion-eligible -> transient
        # cert retained. Not a failure -- the cert exists but its
        # status doesn't permit promotion (e.g. certZ3Candidate).
        # certNotCurrent / certStale are retained as legacy; they
        # are not promoted and not a failure -- they simply lack
        # a current evidence path.
        logWarn("loop_driver", "node " & nodeIdStr &
          " \u{2014} cert status " & certStatus & " not promotion-eligible; transient cert retained (not a persist failure)")
        inc run.promoUnverifiableCount
        run.nodePromoStatus = orchestrationNotVerifiable

proc persistDisprovedCertificate(
    run: var BatchRunState;
    cfg: BatchRunConfig;
    nodeIdStr: string;
    budgeted: BudgetedPayload;
    attemptIR: IrPipelineResult
): bool =
  ## VS-1.3: persist the claim-bound negative (certRed) certificate for a
  ## replay-confirmed disproof without changing the node's reported outcome
  ## (the node remains orchestrationProofFailed / "UAP failed"). The shared
  ## stages.writeDisprovedCertificate resolves the witness target and source
  ## currentness. No verdict, promotion, or exit change.
  if budgeted.counterExample.len == 0 or budgeted.verifiedClaim.isNone:
    return false
  if budgeted.verifiedClaim.get().outcome != clDisproved:
    return false
  var certLogLines: seq[string] = @[]
  let written = writeDisprovedCertificate(
    certDir = cfg.vaultDir,
    sourceRoot = cfg.sourceRoot,
    modulePath = budgeted.uapReq.modulePath,
    functionName = budgeted.uapReq.functionName,
    sourceCode = budgeted.uapReq.sourceCode,
    smtlib2 = attemptIR.smtScript,
    obligationVerdict = (if budgeted.obligationVerdict.isSome:
      some(budgeted.obligationVerdict.get.kind) else: none(ObligationGenerationResultKind)),
    verifiedClaim = budgeted.verifiedClaim,
    counterExample = budgeted.counterExample,
    workUnitIdentity = (if cfg.workUnitIdentities.hasKey(nodeIdStr):
      some(cfg.workUnitIdentities.getOrDefault(nodeIdStr)) else: none(WorkUnitIdentity)),
    onWritten = cfg.onWritten,
    logLines = certLogLines)
  if written.wroteOk:
    logInfo("loop_driver", "DISPROVED certificate persisted: " & nodeIdStr &
      " certTarget=" & written.modulePath & "::" & written.functionName)
  else:
    run.persistFailures.add(nodeIdStr & ": disproof certificate write failed" &
      (if certLogLines.len > 0: " (" & certLogLines.join("; ") & ")" else: ""))
    logError("loop_driver", "PERSIST FAIL: negative certificate for " & nodeIdStr &
      " was not written" & (if certLogLines.len > 0: " (writer: " & certLogLines.join("; ") & ")" else: ""))
  written.wroteOk

proc runSequentialProofStages(
    run: var BatchRunState;
    cfg: BatchRunConfig;
    item: SorterWorkItem;
    stage1: SequencedStage1Result;
    depthSolverMs: var int64;
    maxNodeMs: var int64
): SequentialItemOutcome =
  let nodeIdStr = sorterNodeIdString(item.nodeId)
  # -- Typestate pipeline: Stage 2 (Budget & Proof) --
  if cfg.progressSink != nil:
    cfg.progressSink(nodeIdStr, "verifying")
  logStage(skSwat, nodeIdStr, "verifying", status=ssStarted)
  inc run.report.executionStats.solverInvocationCount

  var cached = stage1.cached[]
  var budgeted = stage2Budget(move(cached), run.budget, stage1.matchingReq, run.irResultMap)

  # Accumulate solver timing for depth stats
  depthSolverMs += budgeted.solverMs
  if budgeted.solverMs > maxNodeMs:
    maxNodeMs = budgeted.solverMs

  if budgeted.timedOut:
    run.report.nodeReports.add(OrchestrationNodeReport(
      nodeId: item.nodeId,
      status: orchestrationTimedOut,
      evidenceLogJson: "node timeout during UAP",
      assuranceTier: "unknown",
      tierResolution: "unavailable"
    ))
    logInfo("loop_driver", "  [" & $run.report.nodeReports.len &
      "/" & $cfg.totalRequests & "] " & nodeIdStr & " \u{2014} timed out")
    return sioContinue

  if not budgeted.verified:
    # VS-1.3: a replay-confirmed disproof persists its claim-bound certRed
    # certificate before the failed-node report is emitted; the node status
    # remains orchestrationProofFailed / exit unchanged.
    if budgeted.counterExample.len > 0 and budgeted.verifiedClaim.isSome and
        budgeted.verifiedClaim.get().outcome == clDisproved:
      discard persistDisprovedCertificate(run, cfg, nodeIdStr, budgeted, # axiom:best-effort(failure recorded in run.persistFailures; node outcome unchanged)
        stage1.attemptIR)
    # UAP failed, skipped by theory, or obligation terminal.
    # P3: osrObligationTerminal maps to orchestrationNotVerifiable
    # (terminal but preserves reproduction detail in evidenceLogJson).
    let status = if budgeted.skipReason == osrBmcSkipped:
        orchestrationSkippedByTheory
      elif budgeted.skipReason == osrObligationTerminal:
        orchestrationNotVerifiable
      else:
        orchestrationProofFailed
    logStage(skSwat, nodeIdStr,
      if status == orchestrationSkippedByTheory:
        "Skipped by theory (BMC incompatible)"
      elif status == orchestrationNotVerifiable:
        "Obligation terminal \u{2014} not verifiable"
      else:
        "UAP failed",
      status = ssFailed)
    run.report.nodeReports.add(OrchestrationNodeReport(
      nodeId: item.nodeId,
      status: status,
      evidenceLogJson: if status == orchestrationSkippedByTheory:
          "UAP skipped by theory (BMC incompatible)"
        elif status == orchestrationNotVerifiable:
          if budgeted.skipDetail.len > 0: budgeted.skipDetail else: $budgeted.skipReason
        else:
          "UAP failed",
      assuranceTier: "unknown",
      tierResolution: "unavailable"
    ))
    logError("loop_driver", "  [" & $run.report.nodeReports.len &
      "/" & $cfg.totalRequests & "] " & nodeIdStr &
      (if status == orchestrationSkippedByTheory:
          " \u{2014} skipped by theory"
        elif status == orchestrationNotVerifiable:
          if budgeted.skipDetail.len > 0: " \u{2014} obligation terminal: " & budgeted.skipDetail
          else: " \u{2014} obligation terminal"
        else:
          " \u{2014} failed"))
    return sioContinue

  # -- Typestate pipeline: Stage 3 (Proven Output) --
  let proven = stage3Proof(move(budgeted), cfg.vaultDir)

  if proven.verified:
    # UAP success: store result and update circuit breaker
    run.uapResults[nodeIdStr] = proven.uapOutput
    # Soft-truth inductive nodes must never inherit the default
    # Verified label if certificate persistence fails; the promotion
    # classification below may still refine this provisional status.
    if proven.report.status == orchestrationInductiveValid:
      run.nodePromoStatus = orchestrationInductiveValid

    # Circuit Breaker: track verification success/failure
    if proven.summary.provenLayer in {
        plkL1Bmc, plkL2Cegar, plkL2Pdr, plkL3Scribe, plkL4Judge, plkUnknown}:
      run.leanstralFailureStreak = 0
    else:
      inc run.leanstralFailureStreak
    if run.leanstralFailureStreak >= run.circuitBreakerThreshold:
      logStage(skReport, "",
        "CIRCUIT BREAKER: Leanstral 0/" &
        $run.circuitBreakerThreshold &
        " success \u{2014} upstream supply chain collapse",
        status=ssSkipped)
      run.circuitBroken = true
      return sioStopDepth

    # Write certificate from main thread (I/O safety, single-threaded vault writes)
    let summaryForStore = persistProvenCertificate(run, cfg, nodeIdStr, proven, stage1.attemptIR)
    storeSummary(summaryCache, summaryForStore)
    # P4: Apply the promotion classification to the node report
    # so the status label is honest about the promotion outcome
    # (verified/failed/noObligation/unverifiable), not just the
    # UAP pipeline result. Promotion eligibility is not kernel scope
    # membership -- a symbol being in scope does not mean it has
    # evidence to promote.
    var finalReport = proven.report
    finalReport.status = run.nodePromoStatus
    run.report.nodeReports.add(finalReport)
    # P3b/R3: the stage-3 log label MUST mirror the actual node status, not a
    # blanket "verified". A Z3-only candidate is NOT a lean-kernel VERIFIED.
    # oracleVerificationVerified is the only final VERIFIED.
    let finalStatus = finalReport.status
    logInfo("loop_driver", "  [" & $run.report.nodeReports.len &
      "/" & $cfg.totalRequests & "] " & nodeIdStr &
      (if finalStatus == orchestrationVerified: " \u{2014} verified"
       else: " \u{2014} " & $finalStatus))

    # PBT adapter hook for non-kernel (empirical) functions
    var entryIsKernel = false
    if registryLookup.hasKey(stage1.parts.functionName):
      entryIsKernel = registryLookup[stage1.parts.functionName].isKernel
    if not entryIsKernel and registryLookup.hasKey(stage1.parts.functionName):
      let repoRoot = parentDir(parentDir(cfg.vaultDir))
      try:
        executePbtAndWriteCert(registryLookup[stage1.parts.functionName], repoRoot)
      except CatchableError as e:
        raise (ref CatchableError)(msg: e.msg)
  else:
    logStage(skSwat, nodeIdStr, "final report build failed",
      status=ssFailed)
    run.report.nodeReports.add(OrchestrationNodeReport(
      nodeId: item.nodeId,
      status: orchestrationProofFailed,
      evidenceLogJson: "final report build failed"
    ))
  sioContinue

proc runParallelDepthPhase(
    run: var BatchRunState;
    cfg: BatchRunConfig;
    requests: seq[OrchestrationProofRequest];
    depthItems: seq[SorterWorkItem];
    depth: int
): bool =
  logInfo("loop_driver", "deterministic-scheduler: depth=" & $depth &
    " items=" & $depthItems.len & " workers=" & $run.workerCount)

  # Phase 2: Parallel execution via createThread + Channel (deterministic order)
  let parallelStartMs = getMonoTime().ticks
  var depthFailed = false
  block parallelExec:
    var parallelResult = false
    try:
      # P3b mirror input: nodes whose scoped IR evidence carries generated
      # obligations must not be terminated by the contract-blind
      # type-directed stage in the parallel path either -- the same gate
      # the sequential path applies at its stage-1 early exits.
      # VS-1 parity inputs are derived from the SAME claim-scoped lookup
      # the sequential path consumes (scopedIrResultForNode): the
      # P4 confirmed-disproof nodes (disprovedNodes -- the carve-out set,
      # derived deterministically in string-sorted order) and the
      # per-node obligation counts the parallel aggregation needs to
      # mirror the sequential P6 attempt accounting.
      var obligationBearingNodes = initHashSet[string]()
      var obligationAttemptCounts = initTable[string, int]()
      var disprovedNodeStrs: seq[string] = @[]
      var scopedIrNodeStrs: seq[string] = @[]
      var controlUnsatNodeStrs: seq[string] = @[]
      var claimBindings = initTable[string, ParallelClaimBinding]()
      for item in depthItems:
        let itemNodeStr = sorterNodeIdString(item.nodeId)
        let itemIR = scopedIrResultForNode(run.irResultMap, itemNodeStr)
        if itemIR.funcName.len > 0:
          if controlObservedUnsat(itemIR):
            controlUnsatNodeStrs.add(itemNodeStr)
          if itemIR.obligationVerdict.kind == ogrGenerated:
            obligationBearingNodes.incl itemNodeStr
            obligationAttemptCounts[itemNodeStr] =
              itemIR.obligationVerdict.obligationCount
          if itemIR.carrierName.isSome:
            scopedIrNodeStrs.add(itemNodeStr)
          if itemIR.verification.status == vsDisproved:
            disprovedNodeStrs.add(itemNodeStr)
          # VS-1.3 parallel parity: carry the already-derived claim / evidence /
          # witness payloads (not the full IR result map) into the worker so
          # the main-thread writer mints the same claim-bound certificate.
          var b = ParallelClaimBinding(
            modulePath: itemIR.modulePath,
            functionName: itemIR.funcName,
            smtScript: itemIR.smtScript,
            obligationVerdict: some(itemIR.obligationVerdict.kind),
            evidence: itemIR.evidence,
            counterExample: itemIR.counterExample)
          if itemIR.evidence.isSome:
            b.claim = attachableCertificateClaim(itemIR.verifiedClaim, itemIR.evidence)
          elif itemIR.verification.status == vsDisproved:
            b.claim = attachableDisproofClaim(itemIR.verifiedClaim, itemIR.counterExample)
          elif itemIR.z3Sat and itemIR.smtScript.len > 0:
            b.claim = attachableSolverClaim(itemIR.verifiedClaim)
          claimBindings[itemNodeStr] = b
      disprovedNodeStrs.sort()  # deterministic string-sorted derivation
      scopedIrNodeStrs.sort()
      var disprovedNodes = initHashSet[string]()
      for ds in disprovedNodeStrs:
        disprovedNodes.incl(ds)
      var scopedIrNodes = initHashSet[string]()
      for ss in scopedIrNodeStrs:
        scopedIrNodes.incl(ss)
      var controlUnsatNodes = initHashSet[string]()
      for cs in controlUnsatNodeStrs:
        controlUnsatNodes.incl(cs)
      parallelResult = runParallelDepthBatchUap(
        run.state, run.report, run.uapResults, depthItems, obligationBearingNodes, disprovedNodes, scopedIrNodes, claimBindings, obligationAttemptCounts, requests, cfg.vaultDir, cfg.sourceRoot, cfg.topologyAnalysis, cfg.maxRounds, run.budget, run.ogrAttemptedCount, run.leanstralFailureStreak, run.circuitBroken, run.circuitBreakerThreshold, run.tfSourceCache, run.tfMemo, run.ioAxiomCount, run.blockThreshold, run.workerCount, cfg.progressSink, run.collectedRefactorTasks, cfg.workUnitIdentities, cfg.reuseContext, cfg.onWritten, controlUnsatNodes)
    except CatchableError as e:
      raise (ref CatchableError)(msg: e.msg)
    depthFailed = not parallelResult
  let parallelElapsedMs = float(getMonoTime().ticks - parallelStartMs) / 1_000_000
  run.timingLog.recordEntry("depth-" & $depth & "-parallel", parallelElapsedMs)
  depthFailed

proc runDepthLoop(
    run: var BatchRunState;
    cfg: BatchRunConfig;
    depthPlan: DepthPlan;
    requests: seq[OrchestrationProofRequest];
    requestMap: Table[SorterNodeId, OrchestrationProofRequest];
    effectiveNodeLimit: int;
    primedReportCount: int;
    remainingFuel: var int
) =
  for depth in 0 .. depthPlan.maxDepth:
    ## Deterministic termination via loop_topology predicate
    let newReportCount = run.report.nodeReports.len - depthPlan.primedReportCount
    if not shouldContinueDepth(newReportCount, depthPlan.effectiveNodeLimit, remainingFuel):
      break
    # AGENT-D: Deterministic scheduler -- sort depth items for deterministic parallel dispatch.
    # Sort by nodeId string to guarantee identical processing order regardless of
    # topological insertion order within the same dependency depth level.
    let depthItems = depthPlan.depthToItems.getOrDefault(depth, @[]).sorted(
      proc(a, b: SorterWorkItem): int =
        cmp(sorterNodeIdString(a.nodeId), sorterNodeIdString(b.nodeId)))
    var depthFailed = false
    let depthStartMs = getMonoTime().ticks div 1_000_000
    var depthSolverMs = 0'i64
    var maxNodeMs = 0'i64

    if run.workerCount > 1 and depthItems.len > 1:
      depthFailed = runParallelDepthPhase(run, cfg, requests, depthItems, depth)
    else:
      # Sequential execution via typestate pipeline
      # Build HashSet via loop_topology for O(1) "already verified" lookups
      var verifiedIds = computeVerifiedIds(run.report.nodeReports)
      for item in depthItems:
        let nodeIdStr = sorterNodeIdString(item.nodeId)
        let stage1 = runSequentialStage1(run, cfg, item, nodeIdStr, verifiedIds,
          effectiveNodeLimit, primedReportCount, requestMap)
        if not stage1.proceed:
          if stage1.stopDepth:
            break
          continue
        if runSequentialProofStages(run, cfg, item, stage1, depthSolverMs, maxNodeMs) == sioStopDepth:
          break

    let depthEndMs = getMonoTime().ticks div 1_000_000
    # AGENT-D: Record depth-level timing
    if run.workerCount <= 1 or depthItems.len <= 1:
      run.timingLog.recordEntry("depth-" & $depth & "-sequential",
        float(depthEndMs - depthStartMs))
    addDepthExecutionStat(
      run.report,
      dependencyDepth = depth,
      startedAtMs = depthStartMs,
      endedAtMs = depthEndMs,
      solverElapsedMs = depthSolverMs,
      maxSolverElapsedMs = maxNodeMs,
      activeNodeCount = depthItems.len,
      workerCount = (if run.workerCount > 1: run.workerCount else: 1),
      resourceSnapshot = ResourceSnapshot(availableMemoryBytes: 0, cpuLoadRatio: 0.0, recommendedLimit: 0)
    )
    ## Decrement fuel after processing each depth level
    remainingFuel -= FuelPerDepthLevel
    if depthFailed or run.circuitBroken:
      break

proc runBatchUapOrchestration*(
  initialState: SorterState;
  requests: seq[OrchestrationProofRequest];
  vaultDir: string;
 topologyAnalysis: TopologyAnalysis = TopologyAnalysis();
  maxRounds: int = 6;
  progressSink: BatchUapProgressSink = nil;
  stallCount: int = 0;
  preComputedIrResults: seq[IrPipelineResult] = @[];
  preComputedIrProvided: bool = false;
  sharedIrMemoCache: Table[string, IrPipelineResult] = initTable[string, IrPipelineResult]();
  skipIrPipeline: bool = false;
  kernelTotal: int = 0;
  targetVkd: string = ""; fresh: bool = false; certDir: string = ""; sourceRoot: string = "";
  workUnitIdentities: Table[string, WorkUnitIdentity] = initTable[string, WorkUnitIdentity](); reuseContext: ReuseVerificationContext = defaultReuseVerificationContext();
  preHydratedRows: seq[OrchestrationNodeReport] = @[];
  onWritten: CertificateWriteObserver = nil
): BatchUapReport {.raises: [CatchableError, IOEffect], axiomEffect: IOEffect, tags: [RootEffect, TimeEffect, AxiomIOEffect, IOEffect].} =
  if not verifyInfrastructure():
    logError("loop_driver", "Pre-flight check failed. Set AXIOM_SKIP_SOLVER_CHECK=1 to bypass.")
    return BatchUapReport(
      orchestrationReport: OrchestrationReport(),
      uapResults: initTable[string, UniversalPipelineResult](),
      budget: initProofBudget(),
      refactorTasks: @[])

  generatePbtRegistry()
  logInfo("loop_driver", "PBT Registry: " & $getPbtRegistrySize() & " properties registered")
  if getPbtRegistrySize() == 0:
    logWarn("loop_driver", "PBT Registry empty \u{2014} empirical functions will be skipped")

  let irSelection = populateIrPipeline(requests, preComputedIrResults,
    preComputedIrProvided, sharedIrMemoCache, skipIrPipeline, kernelTotal, targetVkd)
  var run = initBatchRunState(initialState, requests, stallCount, fresh,
    reuseContext, preHydratedRows, irSelection.irResultMap,
    irSelection.irPipelineFailures, irSelection.differential)
  let cfg = BatchRunConfig(
    vaultDir: vaultDir,
    topologyAnalysis: topologyAnalysis,
    maxRounds: maxRounds,
    progressSink: progressSink,
    workUnitIdentities: workUnitIdentities,
    reuseContext: reuseContext,
    onWritten: onWritten,
    fresh: fresh,
    certDir: certDir,
    sourceRoot: sourceRoot,
    totalRequests: requests.len)

  ## Fuel counter: deterministic, CPU-independent termination bound.
  ## Complements wall-clock timeout with a step-count guarantee.
  let planRes = primeAndPlan(run, requests, vaultDir, progressSink, fresh,
    certDir, sourceRoot, workUnitIdentities, reuseContext)
  var remainingFuel = DefaultOrchestratorFuel
  runDepthLoop(run, cfg, planRes.depthPlan, requests, planRes.requestMap,
    planRes.effectiveNodeLimit, planRes.primedReportCount, remainingFuel)

  # AGENT-D: Record total wall time and log timing report.
  # R7 determinism: the full timing report (depth-*, Pipeline total) is
  # profiling output with wall-clock values -- emitted only when AXIOM_PROFILE
  # is set, so default runs produce byte-identical logs. Wall-clock totals
  # remain in executionStats (JSON runtimeMeta).
  run.report.executionStats.totalWallTimeMs = int64(run.timingLog.pipelineElapsedMs())
  if existsEnv("AXIOM_PROFILE"):
    logInfo("loop_driver", "batch-uap: " & run.timingLog.formatTimingReport())

  # Verification-Gate (post-execution): verify UAP produced results
  let verifiedCount = run.uapResults.len
  if requests.len == 0:
    logInfo("loop_driver", "Verification-Gate: 0 UAP requests \u{2014} UAP execution skipped")
  elif verifiedCount > 0:
    logInfo("loop_driver", "Verification-Gate: " & $verifiedCount & " entries processed by UAP pipeline")
  else:
    logWarn("loop_driver", "Verification-Gate: UAP produced 0 results (requests=" & $requests.len & ")")

  # -- P6: Wire OGR/PAR counters into execution stats --
  # B3: The canonical obligation metrics file (data/metrics/obligation_metrics.json)
  # is NO LONGER written on the prove path. The counters below are preserved on
  # report.executionStats (and serialized into the canonical report document by
  # wf_render), so the canonical verification result is lossless. Persistence of
  # the derived obligation metrics is delegated to the internal MEAS materializer,
  # which consumes a completed report snapshot -- prove itself performs no tracked
  # repository mutation (STATE/R6: zero uncontrolled tracked writes).
  run.report.executionStats.obligationGeneratedCount = run.ogrGeneratedCount
  run.report.executionStats.obligationAttemptedCount = run.ogrAttemptedCount
  run.report.executionStats.targetsWithObligations = run.ogrTargetsWithObligations
  run.report.executionStats.eligibleTargets = run.ogrEligibleTargets

  BatchUapReport(
    orchestrationReport: run.report,
    uapResults: run.uapResults,
    budget: run.budget,
    refactorTasks: run.collectedRefactorTasks,
    persistFailures: run.persistFailures,
    irPipelineFailures: run.irPipelineFailures,
    differential: run.differential,
    promotionClassifications: PromotionClassificationCounts(
      verified: run.promoVerifiedCount,
      noObligation: run.promoNoObligationCount,
      unverifiable: run.promoUnverifiableCount,
      failed: run.promoFailedCount
    )
  )
