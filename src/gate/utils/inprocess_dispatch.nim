import core/trusted/layer_declaration
axiomLayer "gate"
{.push raises: [CatchableError].}

## inprocess_dispatch.nim — In-process gate dispatch with cgroups bypass
##
## Provides a lightweight dispatch path for gates that have been verified
## safe to run in-process (no external dependencies, no global mutable state).
##
## Phase C-2: InProcessGateContext + lightweight gate dispatch logic
## Phase C-3: cgroups optional bypass via AXIOM_LOW_OVERHEAD=1
##
## Architecture:
##   - Gate proc registry maps gate IDs to verified in-process procs
##   - tryDispatchInProcess() checks allowlist → calls proc directly
##   - Fallback to subprocess when gate not on allowlist
##   - AXIOM_INPROCESS_DISPATCH=off disables the in-process path
##   - AXIOM_LOW_OVERHEAD=1 skips cgroups wrapping (saves systemd-run overhead)
##
## See: docs/spec/precommit_pipeline_optimization.md

import std/times
import std/os
import std/strutils
import std/json
import std/strformat
import core/trusted/env_access
import gate/gate_types
import core/parsers/safe_parsers
import core/results
import gate/utils/gate_safety_macro
import gate/runners/trust_commit_scope_gate as runTrustCommitScopeGate  # DEBT#471 in-process adapter (no cycle: runner does not import this module)
import gate/runners/decision_binding_gate as runDecisionBindingGate  # DEBT#497 follow-up in-process adapter (no cycle: runner does not import this module)
import gate/runners/delegation_enforcer as runDelegationEnforcer  # DEBT#497 follow-up in-process adapter (no cycle: runner does not import this module)
import core/trusted/axiom_pragmas

# ─── In-Process Gate Proc Type ──────────────────────────────────────────────

type InProcessGateProc* = proc(
  ctx: InProcessGateContext
): GateResult {.gcsafe, raises: [].}

## Registry mapping gate IDs to their in-process implementations.
## Gates are added here only after:
##   1. Compile-time assertGateSignature() verification
##   2. Manual review for thread-safety
##   3. Integration test pass
## NOTE: Single-threaded orchestrator — writes only at init, reads during dispatch.
var inProcessRegistry*: seq[tuple[gateId: string, runner: InProcessGateProc]] = @[]

# ─── Registration ───────────────────────────────────────────────────────────

proc registerInProcessGate*(gateId: string; runner: InProcessGateProc) {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Register a gate for in-process execution.
  ## Only call at module initialization time (not thread-safe for concurrent writes).
  inProcessRegistry.add((gateId, runner))

# ─── Lookup ─────────────────────────────────────────────────────────────────

proc findInProcessRunner(gateId: string): InProcessGateProc {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Look up an in-process runner by gate ID.
  ## Returns nil if not registered.
  for entry in inProcessRegistry:
    if entry.gateId == gateId:
      return entry.runner
  return nil

# ─── Pure helper procs for approved light gates ─────────────────────────────

const
  DocAgmdPath = "AGENTS.md"
  DocRequiredSections = ["§0.", "§1.", "§2.", "§3."]
  DocRequiredDocs = [
    "docs/agents/architecture.md",
    "docs/agents/core_rules.md",
    "docs/agents/rules_workflow.md",
  ]
  DocHistoryDir = "docs/history/"

proc readFileAt*(repoRoot, relPath, label: string): string {.gcsafe, raises: [].} =
  try:
    result = readFile(repoRoot / relPath)
  except CatchableError:
    result = ""

proc jsonString*(node: JsonNode): string {.gcsafe, raises: [].} =
  if node == nil or node.kind != JString:
    return ""
  result = node.getStr("")

proc jsonInt*(node: JsonNode): int {.gcsafe, raises: [].} =
  if node == nil or node.kind != JInt:
    return 0
  result = node.getInt(0)

proc jsonField*(node: JsonNode; key: string): JsonNode {.gcsafe, raises: [], axiomDecision(id = "DECISION-0840", reason = "In-process dispatch must reject malformed gate payloads without raising across the gate boundary", adr = "docs/adr/0025-gateway-landing-authority.md", introduced = "v35").} =
  if node == nil or not node.hasKey(key):
    return nil
  try:
    result = node[key]
  except CatchableError:
    return nil


proc hasRecentDocHistory(repoRoot: string): bool {.gcsafe, raises: [].} =
  let historyDir = repoRoot / DocHistoryDir
  if not dirExists(historyDir):
    return false
  try:
    for entry in walkDir(historyDir):
      if entry.kind == pcFile and entry.path.endsWith(".md"):
        return true
  except OSError:
    return false
  false

proc runDocCompletenessGateInProcess*(ctx: InProcessGateContext): GateResult {.gcsafe, raises: [].} =
  ## Documentation completeness gate using direct file reads.
  ## No git subprocess, no quit(), no global mutation.
  result = GateResult(
    ok: true,
    name: "doc-completeness-gate",
    stdout: "",
    duration: initDuration(),
    failureReason: "")

  var findings: seq[string] = @[]
  let agmdPath = ctx.repoRoot / DocAgmdPath
  if not fileExists(agmdPath):
    findings.add("Missing required documentation: AGENTS.md")
  else:
    let content = readFileAt(ctx.repoRoot, DocAgmdPath, "doc-completeness-gate")
    for section in DocRequiredSections:
      if section notin content:
        findings.add("AGENTS.md missing section: " & section)

  for docPath in DocRequiredDocs:
    let absPath = ctx.repoRoot / docPath
    if not fileExists(absPath):
      findings.add("Missing required documentation: " & docPath)

  if fileExists(ctx.repoRoot / ".git/MERGE_HEAD"):
    findings.add("Merge commit in progress; local-sync discipline requires ax git sync (main landing is the GitHub native MERGE actuator)")

  var changedNim = false
  for f in ctx.stagedFiles:
    if f.endsWith(".nim"):
      changedNim = true
      break

  if changedNim and not hasRecentDocHistory(ctx.repoRoot):
    result.stdout = "WARN: src/*.nim changed but no recent docs/history was found"
  else:
    result.stdout = "Documentation completeness checks passed."

  if findings.len > 0:
    result.ok = false
    result.stdout = findings.join("\n")
    result.failureReason = "Documentation completeness failed"

proc runGateInProcess*(ctx: InProcessGateContext): GateResult {.gcsafe, raises: [].} =
  ## Dispatch an allowlisted light gate without spawning a subprocess.
  # case-converted: ctx.gateId
  if ctx.gateId == "doc-completeness-gate":
    result = runDocCompletenessGateInProcess(ctx)
  elif ctx.gateId == "trust-commit-scope":
    # DEBT#471: delegate to the runner's single judgment SSOT. A standalone AOT
    # link of a registerGate-only runner produces an empty binary, so this
    # in-process path is the enforcement path for this gate.
    result = runTrustCommitScopeGate.runInProcess(ctx)
  elif ctx.gateId == "decision-binding-gate":
    # DEBT#497 follow-up: same closure shape as trust-commit-scope — the
    # runner module has no standalone main (registerGate-only shape), so the
    # subprocess CAS binary is an empty exit-0 shell. Delegate to the runner's
    # single judgment SSOT via its in-process adapter.
    result = runDecisionBindingGate.runInProcess(ctx)
  elif ctx.gateId == "delegation-enforcer":
    # DEBT#497 follow-up: main() was never invoked at top level (hollow
    # standalone link). judgeWireLogs is the same judgment main() runs,
    # value-returning instead of quit()-coded.
    result = runDelegationEnforcer.runInProcess(ctx)
  else:
    result = GateResult(
      ok: false,
      name: "",
      stdout: "Gate not registered for in-process dispatch: " & ctx.gateId,
      stderr: "",
      duration: initDuration())

# ─── Dispatch ───────────────────────────────────────────────────────────────

proc isInProcessDispatchEnabled*(): bool {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## AXIOM_INPROCESS_DISPATCH controls the fast path.
  ## Default is enabled; set "off", "0", "false", or "no" to force subprocess fallback.
  let mode = getAxiomEnv(evInProcessDispatch, "1").toLowerAscii()
  # case-converted: mode
  if mode in ["1", "true", "yes", "on"]:
    result = true
  elif mode in ["0", "false", "no", "off"]:
    result = false
  else:
    result = true

proc tryDispatchInProcess*(
  gate: GateConfig;
  ctx: InProcessGateContext
): tuple[dispatched: bool; gateResult: GateResult] {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Attempt in-process dispatch for a gate.
  ## Returns (true, result) if the gate was dispatched in-process.
  ## Returns (false, default) if the gate must fall back to subprocess.
  ## NOTE: Single-threaded orchestrator — no gcsafe annotation needed.
  if not isInProcessDispatchEnabled():
    return (false, default(GateResult))

  if not isLightGateAllowed(gate.id):
    return (false, default(GateResult))

  let runner = findInProcessRunner(gate.id)
  if runner != nil:
    let start = getTime()
    var gr = runner(ctx)
    gr.duration = getTime() - start
    return (true, gr)

  let start = getTime()
  var gr = runGateInProcess(ctx)
  gr.duration = getTime() - start
  return (true, gr)

# ─── cgroups Bypass ─────────────────────────────────────────────────────────

proc isLowOverheadMode*(): bool {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Check if low-overhead mode is active.
  ## When active, cgroups wrapping is skipped to avoid systemd-run overhead.
  ## Activate via: AXIOM_LOW_OVERHEAD=1
  try:
    return getAxiomEnv(evLowOverhead) == "1"
  except CatchableError:
    return false

proc wrapWithCgroupsIfNeeded*(cmd: string): string {.raises: [], axiomEffect: IOEffect, tags: [AxiomIOEffect, IOEffect, RootEffect], axiomDecision(id = "DECISION-0840", reason = "Cgroup wrapping must degrade to the original command when the wrapper is unavailable", adr = "docs/adr/0025-gateway-landing-authority.md", introduced = "v35").} =
  ## Conditionally wrap a command with cgroups.
  ## Returns the original command unchanged if low-overhead mode is active
  ## or if systemd-run is unavailable.
  if isLowOverheadMode():
    return cmd
  # Delegate to the existing cgroups wrapper
  try:
    let systemdRun = findExe("systemd-run")
    if systemdRun.len == 0:
      return cmd
    return systemdRun &
      " --user --scope --slice=axiom-gate" &
      " --property=CPUQuota=50%" &
      " --property=IOWeight=10" &
      " --property=MemoryHigh=6G" &
      " --property=MemoryMax=8G" &
      " --property=RuntimeMaxSec=300s" &
      " --quiet --collect" &
      " -- " & cmd
  except CatchableError:
    return cmd

{.pop.}