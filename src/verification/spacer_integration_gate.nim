import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
## Spacer Integration Gate — High-speed Bypass Pipeline
##
## Integrates Spacer CHC invariant synthesis with the existing
## CEGAR→Legislator→Judge pipeline, providing a deterministic
## high-speed bypass when Spacer succeeds.
##
## Design: Layer 3 of the 3-Layer Deterministic Architecture.

import std/strutils  # allCharsInSet
import core/trusted/axiom_pragmas_lite
import core/bmc/bmc_generic
import core/bmc/bmc_variable_map
import core/pipeline_core_types  # UniversalPipelineResult
import core/proof/proof_artifact  # ProofArtifact
import core/proof/proof_budget  # z3SafetyNetMs SSOT
import verification/spacer_chc_router
import core/contracts/universal_pipeline_contract
# axiomIoBoundary

type
  IntegrationResult* = object
    success*: bool
    strategy*: string           # "spacer_bypass" or "cegar_fallback"
    invariantSource*: string    # Raw SMT-LIB2 invariant
    leanHint*: string           # Deterministic Lean 4 hint
    solverTimeMs*: int
    status*: string

func isValidSpacerInvariant*(smtExpr: string): bool {.raises: [], axiomDecision(id = "DECISION-SPACER-01", reason = "Reject empty, error-bearing, unsupported, or unbalanced Spacer models before they can become candidate evidence", adr = "docs/spec/fixedpoint_engine_spec.md", introduced = "v34-ws-a").} =
  ## Spacer may answer `sat` while returning `(error ...)` or an empty model.
  ## Neither is an invariant. Reject both before they can be normalized into a
  ## Lean hint or projected as candidate evidence.
  let trimmed = smtExpr.strip()
  if trimmed.len == 0:
    return false
  let lowered = trimmed.toLowerAscii()
  if lowered.contains("(error") or lowered.contains("unsupported"):
    return false
  var depth = 0
  for c in trimmed:
    case c
    of '(':
      inc depth
    of ')':
      dec depth
      if depth < 0:
        return false
    else:
      discard
  depth == 0

func isLinearArithmetic*(smtExpr: string): bool {.raises: [], axiomDecision(id = "DECISION-SPACER-02", reason = "Reject empty or malformed invariant bodies before the linearity filter so they cannot bypass Spacer candidate validation", adr = "docs/spec/fixedpoint_engine_spec.md", introduced = "v34-ws-a").} =
  ## Pre-flight filter: Check if SMT-LIB2 expression is linear integer arithmetic.
  ##
  ## Uses a lightweight tree stack parser to handle nested S-expressions.
  ## Returns false for non-linear operations (variable × variable),
  ## true for linear operations (constant × variable, variable + variable).
  ##
  ## This filter prevents unnecessary Lean REPL invocations for expressions
  ## that omega cannot prove, avoiding high-speed bypass overhead.
  if smtExpr.strip().len == 0:
    return false
  if not isValidSpacerInvariant(smtExpr):
    return false

  var stack: seq[tuple[op: string; depth: int]] = @[]
  var depth = 0
  var i = 0
  
  while i < smtExpr.len:
    let c = smtExpr[i]
    
    if c == '(':
      depth.inc
      # Extract operator
      var op = ""
      var j = i + 1
      while j < smtExpr.len and smtExpr[j] notin {'(', ')', ' ', '\t', '\r', '\n'}:
        op.add(smtExpr[j])
        j.inc
      stack.add((op: op, depth: depth))
      i = j
      continue
    
    elif c == ')':
      depth.dec
      # Remove operator at current depth
      if stack.len > 0 and stack[^1].depth == depth + 1:
        stack.setLen(stack.len - 1)
      i.inc
      continue
    
    elif c in {' ', '\t', '\r', '\n'}:  # All whitespace chars (Z3 pretty-print safe)
      i.inc
      continue
    
    else:
      # Extract operand
      var operand = ""
      while i < smtExpr.len and smtExpr[i] notin {'(', ')', ' '}:
        operand.add(smtExpr[i])
        i.inc
      
      # Check if current top-of-stack operator is *
      if stack.len > 0 and stack[^1].op == "*":
        # Check if operand is a pure literal (integer)
        let isLiteral = operand.allCharsInSet({'0'..'9', '-'})
        if not isLiteral:
          # Look ahead to find next operand
          var j = i
          # Skip whitespace between tokens (critical fix)
          while j < smtExpr.len and smtExpr[j] in {' ', '\t', '\r', '\n'}:
            j.inc
          
          var nextOperand = ""
          while j < smtExpr.len and smtExpr[j] notin {'(', ')', ' '}:
            nextOperand.add(smtExpr[j])
            j.inc
          
          let nextIsLiteral = nextOperand.allCharsInSet({'0'..'9', '-'})
          if not (isLiteral or nextIsLiteral):
            return false  # Non-linear: variable × variable
      continue
  
  true

proc trySpacerIntegration*(
  config: BmcConfig;
  transitions: seq[BmcTransition];
  safetyProperty: string;
  varMap: VariableMapTable;
  scopeCtx: ScopeContextStack;
  timeoutMs: int = z3SafetyNetMs
): IntegrationResult =
  ## Attempt Spacer CHC synthesis with pre-flight filter and scope-aware mapping.
  ##
  ## This is the main entry point for the high-speed bypass pipeline.
  ## If Spacer succeeds and produces a linear invariant that can be
  ## validated by Lean REPL, it bypasses the CEGAR→Legislator pipeline entirely.
  
  # 1. Run Spacer
  let spacerResult = trySpacerInvariantSynthesis(
    transitions, 
    @[(name: "state", sort: "Bool")],  # Simplified for prototype
    safetyProperty, 
    timeoutMs
  )
  
  if not spacerResult.success:
    return IntegrationResult(
      success: false,
      strategy: "cegar_fallback",
      status: spacerResult.status,
      solverTimeMs: spacerResult.solverTimeMs
    )
  
  # 2. Reject error streams and empty/ill-formed invariant bodies.
  if not isValidSpacerInvariant(spacerResult.invariantSource):
    return IntegrationResult(
      success: false,
      strategy: "cegar_fallback",
      status: "invalid_invariant",
      invariantSource: spacerResult.invariantSource,
      solverTimeMs: spacerResult.solverTimeMs
    )

  # 3. Pre-flight filter: Check if invariant is linear arithmetic
  if not isLinearArithmetic(spacerResult.invariantSource):
    return IntegrationResult(
      success: false,
      strategy: "cegar_fallback",
      status: "nonlinear_fallback",
      invariantSource: spacerResult.invariantSource,
      solverTimeMs: spacerResult.solverTimeMs
    )
  
  # 4. Normalize SSA indices using scope-aware variable mapping
  let normalizedInvariant = normalizeSSAIndices(
    spacerResult.invariantSource, varMap, scopeCtx
  )

  # 5. Generate Lean hint with canonical variable names
  let leanHint = smtToLeanHint(normalizedInvariant)

  # 6. Return a CHC candidate result. The CHC query answering `sat` means an
  # inductive model exists; it is NOT a Lean kernel acceptance and it is NOT a
  # standard SMT `unsat` proof of the negated obligation.
  return IntegrationResult(
    success: true,
    strategy: "spacer_bypass",
    invariantSource: normalizedInvariant,
    leanHint: leanHint,
    solverTimeMs: spacerResult.solverTimeMs,
    status: "inductive_valid"
  )

func toUniversalPipelineResult*(spacer: IntegrationResult; nodeId: string): UniversalPipelineResult {.inline.} =
  ## Convert Spacer integration result to UniversalPipelineResult.
  ##
  ## Spacer/CHC is Z3-only candidate evidence. The CHC query's `sat` answer
  ## means an inductive model exists; it is not a Lean kernel acceptance and it
  ## is not VKD. The candidate is preserved as soft truth, never as VERIFIED.
  UniversalPipelineResult(
    vkdFixed4: "",
    smtTrack: UniversalSmtTrack(
      solverStatus: "sat",
      verified: false,
      provenance: ProofProvenance(engine: veZ3Smt2, strategy: "spacer_chc")
    ),
    leanTrack: UniversalLeanTrack(verified: false),
    provenLayer: plkL2Pdr,
    activeInvariant: spacer.invariantSource,
    verificationVerdict: "INDUCTIVE_VALID",
    proofArtifact: ProofArtifact(
      nodeId: nodeId,
      kind: pakProven,
      witnessTrace: spacer.leanHint
    )
  )
{.pop.}
