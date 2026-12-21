import core/trusted/layer_declaration
axiomLayer "infrastructure"
import std/asyncdispatch
import std/asyncfutures
import std/json
import std/os
import std/sequtils
import std/strformat
import std/strutils
import core/lean_lsp_types
import verification/lean_lsp_client
import verification/lean_lsp_feedback
import verification/lean_lsp_tactic
import verification/tactic_backtrack
import verification/unified_trajectory
import core/utils/file_utils
import core/utils/text_utils
import core/runtime_context
import core/logic/lean_diagnostic
import core/axiom_pragmas
import infrastructure/logging_facade
# axiomIoBoundary

proc recordDynamicSearchAttempt(
    i: int; tactic: string; previousGoals: var seq[string];
    feedback: LeanFeedback; maxAttempts: int;
    snapshots: var seq[TacticSnapshot]; snapshotStore: var SnapshotStore;
    tacticHistory: var seq[string]
): tuple[goalDelta: GoalDelta, resetTrigger: GlobalResetTrigger] {.raises: [Exception].} =
  ## Compute goal delta, store a snapshot, and apply global reset logic.
  let goalDelta = computeGoalDelta(previousGoals, feedback.goals)
  let succeeded = not hasErrors(feedback.diagnostics)
  var hypothesesBefore: seq[string] = @[]
  for hyp in feedback.goals:
    if not hyp.startsWith("⊢"):
      hypothesesBefore.add hyp
  let snapshot = TacticSnapshot(
    index: i - 1,
    goalBefore: previousGoals,
    hypothesesBefore: hypothesesBefore,
    tacticApplied: tactic,
    goalAfter: feedback.goals,
    diagnostic: if feedback.diagnostics.len > 0: feedback.diagnostics[0]
                else: LeanDiagnostic(),
    sourceHash: "",
    succeeded: succeeded,
    goalDelta: goalDelta
  )
  snapshots.add(snapshot)
  snapshotStore.store(snapshot)
  previousGoals = feedback.goals
  logInfo("lean_lsp_proof_search", fmt"[backtrack][attempt {i}] delta: resolved={goalDelta.resolvedGoals.len} new={goalDelta.newGoals.len} unchanged={goalDelta.unchangedGoals.len}")
  let (resetTrigger, resetIdx) = shouldReset(snapshots, i, maxAttempts - i, maxAttempts)
  if resetTrigger != grtNone:
    logInfo("lean_lsp_proof_search", fmt"[backtrack][RESET] trigger={resetTrigger} jumping to snapshot {resetIdx}")
    if resetIdx >= 0 and resetIdx < snapshots.len:
      let resetSnap = snapshots[resetIdx]
      previousGoals = resetSnap.goalBefore
      # Clear tactic history from the reset point onward to allow re-exploration.
      while tacticHistory.len > resetIdx + 1:
        discard tacticHistory.pop()
  (goalDelta, resetTrigger)

proc logDynamicSearchAttempt(
    i: int; theoremName, tactic: string; complexity: LeanSpecComplexity;
    feedback: LeanFeedback; goalDelta: GoalDelta;
    resetTrigger: GlobalResetTrigger; hypothesisSuggestions: seq[string]
) {.raises: [].} =
  ## Emit attempt diagnostics, goals, and backtracking trace.
  logInfo("lean_lsp_proof_search", fmt"[lsp][attempt {i}] tactic={tactic}")
  for event in feedback.events:
    logInfo("lean_lsp_proof_search", "[lsp] " & event)
  for goal in feedback.goals:
    logInfo("lean_lsp_proof_search", "[lsp][goal] " & goal)
  for suggestion in hypothesisSuggestions:
    logInfo("lean_lsp_proof_search", "[lsp][suggestion] " & suggestion)
  logStage(skScribe, theoremName,
    "attempt=" & $i & " tactic=" & tactic,
    extra = %*{
      "attempt": i,
      "tactic": tactic,
      "complexityFingerprint": complexity.fingerprint,
      "diagnostics": feedback.diagnostics.mapIt(%*{
        "line": it.line,
        "character": it.character,
        "severity": it.severity,
        "message": it.message
      }),
      "goals": feedback.goals,
      "hypothesisSuggestions": hypothesisSuggestions,
      "goalDelta": {
        "resolved": goalDelta.resolvedGoals,
        "newGoals": goalDelta.newGoals,
        "unchanged": goalDelta.unchangedGoals,
        "isProgressive": isProgressive(goalDelta),
        "isDestructive": isDestructive(goalDelta)
      },
      "resetTrigger": $resetTrigger
    })

proc completeDynamicSearchAttempt(
    searchResult: var LeanSearchResult; theoremName: string;
    complexity: LeanSpecComplexity; i: int; tactic: string;
    tacticHistory: seq[string]; feedback: LeanFeedback
): bool {.raises: [CatchableError].} =
  ## Persist proof-vault evidence and report success when no errors remain.
  if hasErrors(feedback.diagnostics):
    return false
  searchResult.succeeded = true
  searchResult.proofVaultArtifact = saveProofVaultArtifact(
    theoremName = theoremName,
    complexity = complexity,
    attempts = i,
    tactics = tacticHistory,
    goals = feedback.goals
  )
  logStage(skScribe, theoremName, "succeeded on attempt " & $i,
    status = ssSucceeded,
    extra = %*{"attempt": i, "tactic": tactic, "proofVaultArtifact": searchResult.proofVaultArtifact})
  true

func selectNextDynamicTactic(
    feedback: LeanFeedback; complexity: LeanSpecComplexity;
    tacticHistory: seq[string]; tacticPlan: seq[string];
    tacticCursor: int
): tuple[tactic: string, tacticPlan: seq[string], tacticCursor: int] {.raises: [].} =
  ## Pick the next tactic, extending the plan with an adaptive suggestion.
  var plan = tacticPlan
  let adaptiveTactic = generateContextAwareTactic(
    feedback.diagnostics,
    feedback.goals,
    complexity,
    tacticHistory
  )
  if adaptiveTactic.len > 0 and not plan.contains(adaptiveTactic):
    plan.add(adaptiveTactic)
  var cursor = tacticCursor
  while cursor < plan.len and tacticHistory.contains(plan[cursor]):
    inc cursor
  let nextTactic =
    if cursor < plan.len: plan[cursor]
    else: adaptiveTactic
  (nextTactic, plan, cursor)

proc handleDynamicSearchIoError(
    result: var LeanSearchResult; message: string; theoremName: string;
    i: int; client: LeanLspClient
) {.raises: [].} =
  ## Classify I/O failures and stop timed-out Lean LSP children.
  logError("lean_lsp_proof_search", "[lsp][error] " & message)
  let msgTokens = tokenizeLowered(message)
  result.reason =
    if "timeout_exceeded" in msgTokens or "lsp_timeout_error" in msgTokens: "timeout_exceeded"
    else: "io_error"
  result.diagnostics.add(LeanDiagnostic(line: 0, character: 0, severity: 1, message: message))
  logStage(skScribe, theoremName, "attempt=" & $i & " " & result.reason & ": " & message,
    status = if result.reason == "timeout_exceeded": ssTimeout else: ssFailed,
    extra = %*{"attempt": i, "error": message})
  if result.reason == "timeout_exceeded":
    try:
      killProcessTree(client.p)
    except CatchableError:
      discard  # axiom:best-effort(ioboundary catch)

proc runDynamicProofSearch*(
 specPath: string = "";
  workPath: string = "";
  corePath: string = "";
  theoremName: string = "ai_generated_balance_never_negative";
  leanExe: string = "";
  maxAttempts: int = 6
): Future[LeanSearchResult] {.async, warning[BareExcept]: off, raises: [Exception], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, TimeEffect, RootEffect].} =
  var result = LeanSearchResult(
    succeeded: false,
    attempts: 0,
    finalTactic: "",
    reason: "",
    diagnostics: @[],
    goals: @[],
    tacticTrace: @[],
    hypothesisSuggestions: @[],
    proofVaultArtifact: ""
  )
  ## Tactic Backtrack Engine: snapshot store for goal-aware proof search
  var snapshotStore = initSnapshotStore("logs/tactic_snapshots")
  var snapshots: seq[TacticSnapshot] = @[]
  var previousGoals: seq[string] = @[]
  
  let resolvedSpecPath =
    if specPath.len > 0: specPath
    else: joinPath("src", "verification", "spec.lean")
  let resolvedWorkPath =
    if workPath.len > 0: workPath
    else: joinPath("src", "verification", "proof_search_attempt.lean")
  let resolvedCorePath =
    if corePath.len > 0: corePath
    else: joinPath("src", "core")
  if not fileExists(resolvedSpecPath):
    result.diagnostics = @[LeanDiagnostic(line: 0, character: 0, severity: 1, message: "missing spec file")]
    return result
  if not dirExists(resolvedCorePath):
    result.diagnostics = @[LeanDiagnostic(line: 0, character: 0, severity: 1, message: "missing core directory")]
    return result
  let baseSpec = readFileSafe(resolvedSpecPath)
  let generatedSpec = appendGeneratedCoreSpec(baseSpec, resolvedCorePath)
  let complexity = analyzeSpecComplexity(generatedSpec.source)
  if generatedSpec.structureCount == 0 and generatedSpec.enumCount == 0 and generatedSpec.functionCount == 0:
    result.diagnostics = @[LeanDiagnostic(line: 0, character: 0, severity: 1, message: "core parse produced empty specification")]
    return result
  let generatedSpecArtifact = writeGeneratedSpecArtifact(generatedSpec.source)
  logStage(skScribe, "spec-generator",
    "structures=" & $generatedSpec.structureCount & " enums=" & $generatedSpec.enumCount &
    " functions=" & $generatedSpec.functionCount,
    extra = %*{
      "corePath": resolvedCorePath,
      "untrustedFunctionCount": generatedSpec.untrustedFunctionCount,
      "warnings": generatedSpec.warnings,
      "complexitySummary": complexity.summary,
      "complexityFingerprint": complexity.fingerprint,
      "generatedSpecArtifact": generatedSpecArtifact,
      "generatedSpecLength": generatedSpec.source.len
    })
  for warning in generatedSpec.warnings:
    logWarn("lean_lsp_proof_search", "[spec][warning] " & warning)
  var ctx = newVerificationRuntimeContext()
  var client = ctx.startLeanLsp(leanExe)
  if not (await client.initialize(getCurrentDir())):
    client.shutdown(ctx)
    result.diagnostics = @[LeanDiagnostic(line: 0, character: 0, severity: 1, message: "lean lsp initialize failed")]
    return result
  
  var tacticPlan = buildInitialTacticStrategy(complexity)
  let warmStartTactics = loadWarmStartTactics(theoremName, complexity)
  for idx in countdown(warmStartTactics.high, 0):
    if not tacticPlan.contains(warmStartTactics[idx]):
      tacticPlan.insert(warmStartTactics[idx], 0)
  if tacticPlan.len == 0:
    tacticPlan = @["omega"]
  var tacticCursor = 0
  var tactic = tacticPlan[tacticCursor]
  var tacticHistory: seq[string] = @[]
  for i in 1 .. maxAttempts:
    let source = theoremSource(generatedSpec.source, theoremName, tactic)
    discard writeFileSafe(resolvedWorkPath, source)
    
    # 2. JSON-RPC sequence integrity: initialize context with didOpen on new attempt
    client.openDocument(resolvedWorkPath, source)
    
    try:
      let feedback = await collectFeedbackWithHardTimeout(
        client,
        lineOfTactic(source, tactic),
        computeProofAttemptTimeoutMs(complexity, i)
      )
      result.attempts = i
      result.finalTactic = tactic
      result.reason = ""
      result.diagnostics = feedback.diagnostics
      result.goals = feedback.goals
      tacticHistory.add(tactic)
      result.tacticTrace = tacticHistory
      
      let attemptState = recordDynamicSearchAttempt(
        i, tactic, previousGoals, feedback, maxAttempts,
        snapshots, snapshotStore, tacticHistory)
      let goalDelta = attemptState.goalDelta
      let resetTrigger = attemptState.resetTrigger
      let hypothesisSuggestions = inferMissingHypotheses(feedback.diagnostics, feedback.goals)
      result.hypothesisSuggestions = hypothesisSuggestions
      logDynamicSearchAttempt(i, theoremName, tactic, complexity, feedback,
        goalDelta, resetTrigger, hypothesisSuggestions)
      if completeDynamicSearchAttempt(result, theoremName, complexity, i,
          tactic, tacticHistory, feedback):
        break
      let nextTactic = selectNextDynamicTactic(feedback, complexity,
        tacticHistory, tacticPlan, tacticCursor)
      tactic = nextTactic.tactic
      tacticPlan = nextTactic.tacticPlan
      tacticCursor = nextTactic.tacticCursor
    except IOError as e:
      # 1. Async session timeout feedback transmission
      handleDynamicSearchIoError(result, e.msg, theoremName, i, client)
      # On timeout, terminate to request simpler tactic from AI
      break
    except CatchableError as e:
      logInfo("lean_lsp_proof_search", "[lsp][fatal] " & e.msg)
      result.reason = "fatal_error"
      logStage(skScribe, theoremName, "attempt=" & $i & " fatal: " & e.msg,
        status = ssFailed,
        extra = %*{"attempt": i, "error": e.msg})
      break
    
    await sleepAsync(500)
    
  client.shutdown(ctx)
  result




