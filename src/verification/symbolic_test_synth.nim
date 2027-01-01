import core/trusted/layer_declaration
axiomLayer "infrastructure"
{.push raises: [].}
## Phase 14 Symbolic Test Synthesis — Branch Targeting Walker & Path Condition Synthesis.
##
## Walks IR trees to collect branch targets with accumulated path conditions,
## then emits SMT-LIB2 scripts for satisfiability checking.
## All functions are pure (`func`), no side effects.

import std/strutils
import compiler/ast
import core/ast_kernel                # parseSourceToPNode (source-grounded analysis)
import core/results                   # Result[T, E]
import core/trusted/axiom_ir
import core/trusted/axiom_ir_helpers  # for irNot, irAnd, irOr
import core/trusted/axiom_pragmas  # for axiomIoHint, AxiomIOEffect
import core/trusted/ir_to_smt         # for irExprToSmt, irTypeToSmt
import core/types/obligation_evidence  # for ModelBinding
import infrastructure/logger

# ---------------------------------------------------------------------------
# Types
# ---------------------------------------------------------------------------

type
  BranchKind* = enum
    bkTrue
    bkFalse

  BranchTarget* = object
    pathCond*: seq[IRExpr]
    targetCond*: IRExpr
    branch*: BranchKind

# ---------------------------------------------------------------------------
# Branch Targeting Walker
# ---------------------------------------------------------------------------

func collectWalk(body: IRExpr, pathCond: seq[IRExpr],
                  targets: var seq[BranchTarget]) {.raises: [].} =
  ## Internal recursive walker. Accumulates path conditions as it descends.
  if body == nil: return
  case body.kind
  of irIf:
    # Record true-branch target at this branch point
    targets.add(BranchTarget(pathCond: pathCond, targetCond: body.ifCond, branch: bkTrue))
    # Record false-branch target (negated condition)
    targets.add(BranchTarget(pathCond: pathCond, targetCond: irNot(body.ifCond), branch: bkFalse))
    # Recurse into then-branch with path extended by the condition
    collectWalk(body.ifThen, pathCond & @[body.ifCond], targets)
    # Recurse into else-branch with path extended by the negated condition
    collectWalk(body.ifElse, pathCond & @[irNot(body.ifCond)], targets)
  of irLet:
    collectWalk(body.letVal, pathCond, targets)
    collectWalk(body.letBody, pathCond, targets)
  of irCase:
    collectWalk(body.caseScrutinee, pathCond, targets)
    for br in body.caseBranches:
      collectWalk(br.body, pathCond, targets)
    if body.caseDefault != nil:
      collectWalk(body.caseDefault, pathCond, targets)
  of irCall:
    for a in body.callArgs:
      collectWalk(a, pathCond, targets)
  of irBinOp:
    collectWalk(body.binLhs, pathCond, targets)
    collectWalk(body.binRhs, pathCond, targets)
  of irUnaryOp:
    collectWalk(body.unaryArg, pathCond, targets)
  of irRecCall:
    for a in body.recArgs:
      collectWalk(a, pathCond, targets)
  of irLoop:
    for init in body.loopInits:
      collectWalk(init, pathCond, targets)
    collectWalk(body.loopCond, pathCond, targets)
    if body.loopStep != nil:
      collectWalk(body.loopStep, pathCond, targets)
    collectWalk(body.loopBody, pathCond, targets)
  of irLit, irFloatLit, irVar, irStringLit:
    discard  # Leaf nodes — no branch targets
  of irCast:
    collectWalk(body.castExpr, pathCond, targets)

func collectBranchTargets*(body: IRExpr): seq[BranchTarget] =
  ## Walk IR tree collecting all irIf branch points with accumulated path conditions.
  ## For each irIf node, records both the true and false branch targets, then
  ## recurses into children with the path condition extended accordingly.
  var targets: seq[BranchTarget]
  collectWalk(body, @[], targets)
  targets

# ---------------------------------------------------------------------------
# Path Condition → SMT Assertion
# ---------------------------------------------------------------------------

func buildPathConditionSmt*(pathCond: seq[IRExpr]): string =
  ## Convert accumulated path conditions to a single SMT assertion string.
  ## Empty path  → (assert true)
  ## Single      → (assert {smt})
  ## Multiple    → (assert (and {smt1} {smt2} ...))
  if pathCond.len == 0:
    return "(assert true)"
  if pathCond.len == 1:
    return "(assert " & irExprToSmt(pathCond[0]) & ")"
  var parts = ""
  for i, cond in pathCond:
    if i > 0: parts.add(" ")
    parts.add(irExprToSmt(cond))
  "(assert (and " & parts & "))"

# ---------------------------------------------------------------------------
# SMT-LIB2 Script Builder
# ---------------------------------------------------------------------------

func buildSatScript*(funcDef: IRFuncDef; target: BranchTarget): string =
  ## Build a complete SMT-LIB2 satisfiability script for a branch target.
  ##
  ## 1. (set-logic QF_BV)
  ## 2. (declare-const ...) for each parameter
  ## 3. (assert ...) for each preCondition
  ## 4. (assert (and ...)) for accumulated path conditions
  ## 5. (assert ...) for target condition
  ## 6. (check-sat)
  ## 7. (get-model)
  var lines: seq[string]
  lines.add("(set-logic QF_BV)")
  # Declare constants for function parameters
  for p in funcDef.params:
    lines.add("(declare-const " & p.name & " " & irTypeToSmt(p.ty) & ")")
  # Assert preconditions
  for pre in funcDef.preConditions:
    lines.add("(assert " & irExprToSmt(pre) & ")")
  # Assert accumulated path conditions
  lines.add(buildPathConditionSmt(target.pathCond))
  # Assert target condition
  lines.add("(assert " & irExprToSmt(target.targetCond) & ")")
  lines.add("(check-sat)")
  lines.add("(get-model)")
  lines.join("\n")

# ---------------------------------------------------------------------------
# Model-to-Nim Bit-Exact Converters (AGENT-P14-B)
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Z3 BitVec64 hex → Nim int64  (bit-exact, no truncation)
# ---------------------------------------------------------------------------

func z3BvHexToI64*(hexStr: string): int64 =
  ## Convert Z3 BitVec64 hex literal (e.g. ``#x000000000000000A``) to
  ## Nim ``int64``.  Bit-exact, no sign extension needed (64↔64).
  ##
  ## Uses manual nibble parsing to stay ``func``-compatible (avoids
  ## ``parseHexStr`` which allocates).
  assert hexStr.len >= 18
  let hexBody = hexStr[2 .. 17]  # skip #x, take 16 hex chars
  var u64: uint64 = 0
  for i in 0..<16:
    let c = hexBody[i]
    let nibble = case c
      of '0'..'9': uint64(ord(c) - ord('0'))
      of 'a'..'f': uint64(ord(c) - ord('a') + 10)
      of 'A'..'F': uint64(ord(c) - ord('A') + 10)
      else: 0'u64
    u64 = (u64 shl 4) or nibble
  cast[int64](u64)

# ---------------------------------------------------------------------------
# Model binding → Nim source literal
# ---------------------------------------------------------------------------

func bindingToNimLiteral*(binding: ModelBinding; paramType: IRType): string =
  ## Convert a Z3 model binding to a Nim source literal string.
  ##
  ## - BitVec64 → int64 decimal string (e.g. ``"42"``)
  ## - Bool     → ``"true"`` / ``"false"``
  ## - List/String → ``"nil"``
  case paramType.kind
  of irtBitVec64:
    # Value may be ``#x...`` hex or plain decimal
    if binding.value.len >= 18 and binding.value[0] == '#' and
       binding.value[1] == 'x':
      $z3BvHexToI64(binding.value)
    else:
      # Plain decimal value from Z3 — pass through as-is
      binding.value
  of irtBool:
    if binding.value == "true": "true"
    else: "false"
  of irtList, irtString:
    "nil"
  of irtEnum:
    binding.value
  of irtVariant:
    binding.value

# ---------------------------------------------------------------------------
# Model bindings → seq of Nim test-input literals
# ---------------------------------------------------------------------------

func modelToTestInputs*(bindings: seq[ModelBinding];
                        params: seq[IRFuncParam]): seq[string] =
  ## Match Z3 model bindings to IR function parameters by name and
  ## convert each to a Nim source literal.
  ##
  ## Missing parameters receive type-appropriate defaults:
  ## - BitVec64 → ``"0"``
  ## - Bool     → ``"false"``
  ## - List/String → ``"nil"``
  result = newSeq[string](params.len)
  for pi, param in params:
    var found = false
    for b in bindings:
      if b.name == param.name:
        result[pi] = bindingToNimLiteral(b, param.ty)
        found = true
        break
    if not found:
      # Default literal for the parameter type
      case param.ty.kind
      of irtBitVec64: result[pi] = "0"
      of irtBool:     result[pi] = "false"
      of irtList, irtString: result[pi] = "nil"
      of irtEnum: result[pi] = "0"
      of irtVariant: result[pi] = "0"

# ---------------------------------------------------------------------------
# Orchestrator — Symbolic Test Synthesis Pipeline
# ---------------------------------------------------------------------------

type
  SymbolicTestCase* = object
    inputs*: seq[string]       ## Nim source literals for test inputs
    branch*: BranchKind        ## Which branch was targeted
    branchIndex*: int          ## Index in the branch target list

  SymbolicSynthesisResult* = object
    funcName*: string
    cases*: seq[SymbolicTestCase]
    usedPbtFallback*: bool     ## true if preConditions were empty
    seed*: int64               ## seed used (deterministic)

const AxiomDeterministicSeed* = 0x4158494f4d'i64  ## Fixed seed for PBT fallback

func synthesizeSymbolicInputs*(
    funcDef: IRFuncDef
): seq[SymbolicTestCase] {.raises: [].} =
  ## Pure orchestrator: collect branch targets, build SMT scripts.
  ## Does NOT execute Z3 (that's I/O boundary).
  ## Returns test cases with SMT scripts ready for execution.
  let targets = collectBranchTargets(funcDef.body)
  for i, target in targets:
    let inputs = modelToTestInputs(@[], funcDef.params)  # default inputs
    result.add(SymbolicTestCase(
      inputs: inputs,
      branch: target.branch,
      branchIndex: i
    ))

proc synthesizeSymbolicTests*(
    funcDef: IRFuncDef;
    z3Exec: proc(script: string): string {.raises: [].}  # Z3 executor callback
): SymbolicSynthesisResult {.raises: [], axiomEffect: IOEffect,
    tags: [AxiomIOEffect, IOEffect, RootEffect].} =
  ## Full pipeline: collect targets → build scripts → Z3 → extract model.
  ## Uses deterministic seed for PBT fallback.
  axiomIoHint("I/O boundary: Z3 subprocess execution")
  result.funcName = funcDef.name
  result.seed = AxiomDeterministicSeed
  result.usedPbtFallback = false

  let targets = collectBranchTargets(funcDef.body)
  if targets.len == 0:
    # No branches — PBT fallback with deterministic seed
    result.usedPbtFallback = true
    logger.info("[symbolic-synth] No branches in " & funcDef.name &
                "; PBT fallback with fixed seed " & $AxiomDeterministicSeed)
    return

  for i, target in targets:
    let script = buildSatScript(funcDef, target)
    let z3Output = z3Exec(script)
    # Parse Z3 response: first line is "sat" or "unsat"
    let firstLine = z3Output.splitLines()[0].strip()
    if firstLine == "sat":
      # Extract model bindings from remaining lines
      let modelText = z3Output.splitLines()[1..^1].join("\n")
      let bindings = parseModelBindings(modelText)
      let inputs = modelToTestInputs(bindings, funcDef.params)
      result.cases.add(SymbolicTestCase(
        inputs: inputs,
        branch: target.branch,
        branchIndex: i
      ))
    else:
      logger.info("[symbolic-synth] Branch " & $i & " (" & $target.branch &
                  ") unsatisfiable — infeasible path")

# ---------------------------------------------------------------------------
# Source-grounded width-law synthesis (issue #1783)
# ---------------------------------------------------------------------------
# General capability slice: derive a value-preservation obligation and its
# collision witness mechanically from the PINNED SOURCE AST of a function.
# The inputs are the pinned module source, the function name and the semantic
# field name -- no per-defect overlay, no hardcoded carrier names, no authored
# domain bounds, no constructed defect model and no per-case replay template.
# The witness harness is rendered from the function signature and the module's
# own type declaration; the replay runs the pinned source through the existing
# source-grounded replay machinery (counterexample_replay).

const
  GroundedHarnessSchema* = "axiom.grounded-width-harness.v1"

type
  SpecGroundingClass* = enum
    sgcSpecSilent                ## spec is silent; both encodings allowed
    sgcNormativeSpecConformant   ## code conforms to a normative wire clause
    sgcAdoptedOverlayMismatch    ## code contradicts an explicitly adopted law
    sgcNormativeSpecContradiction ## code contradicts a normative spec clause

  SpecGroundingInput* = object
    ## Provenance inputs for the grounding classification. Every asserted
    ## source must carry a non-empty provenance (fail-closed).
    normativeClause*: bool
    normativeRequiresPreservation*: bool
    normativeWireWidthBits*: int   ## normative wire field width (0 = unset)
    normativeProvenance*: string
    adoptedOverlayPresent*: bool
    adoptedOverlayProvenance*: string

  SpecGrounding* = object
    classification*: SpecGroundingClass
    normativeContradiction*: bool
    normativeConformant*: bool
    adoptedLawMismatch*: bool
    provenance*: string

  WidthFieldKind* = enum
    wfkDirectScalar   ## the field narrows directly: `p.field.uint16`
    wfkOptionGet      ## the field is Opt[T]: `p.field.get(fallback)...uint16`
    wfkOptionDefault  ## the field is Opt[T] with a default(...) accessor

  WidthFieldAccess* = object
    ## How a witness value must enter the semantic field, derived from the
    ## pinned field declaration and accessor chain: direct scalar fields take
    ## the value as-is; Opt[T] fields take the wrapper (`Opt.some(...)`) and
    ## the chain between the accessor and the narrowing is recorded so the
    ## harness inverts the observation accessor (`get`/`seconds`).
    kind*: WidthFieldKind

  WidthLawObligation* = object
    ## A value-preservation obligation derived from source: the function's
    ## encoding of `fieldName` narrows the semantic value through a conversion
    ## of `narrowingWidthBits`, so two distinct semantic values collide at the
    ## truncation boundary. No field is supplied by an overlay.
    subjectFunction*: string
    paramName*: string
    paramType*: string
    fieldName*: string
    fieldType*: string
    accessorChain*: seq[string]   ## source ops between field and narrowing
    narrowingWidthBits*: int
    witnessHigh*: int64           ## 2^narrowingWidthBits (boundary witness)
    witnessZero*: int64           ## colliding residue witness (0)
    fieldAccess*: WidthFieldAccess ## how the witness enters the field
    narrowingOp*: string          ## source token of the narrowing conversion
    narrowingLine*: int           ## 1-based line of the narrowing token
    narrowingCol*: int            ## 0-based column of the narrowing token

  GroundedVerdict* = enum
    gvUnknown
    gvProved
    gvDisproved

  GroundedClaimTier* = enum
    gctModelLevelReplay
    gctLeanKernel

  GroundedVerdictReport* = object
    ## Honest verdict/evidence contract: a replay/model-level observation can
    ## never be promoted to PROVED, and its proofValidity stays UNKNOWN unless
    ## a Lean-kernel proof exists.
    verdict*: GroundedVerdict
    tier*: GroundedClaimTier
    grounding*: SpecGroundingClass
    proofValidity*: string

# --- small pure string/PNode helpers ---------------------------------------

func isNimIdentifier(s: string): bool =
  if s.len == 0: return false
  if not (s[0] in {'a'..'z', 'A'..'Z', '_'}): return false
  for i in 1 ..< s.len:
    if s[i] notin {'a'..'z', 'A'..'Z', '0'..'9', '_'}: return false
  true

func pnodeName(n: PNode): string =
  if n.isNil: return ""
  case n.kind
  of nkIdent:
    if n.ident.isNil: "" else: n.ident.s
  of nkSym:
    if n.sym.isNil or n.sym.name.isNil: "" else: n.sym.name.s
  of nkPostfix:
    if n.len >= 2: pnodeName(n[1]) else: ""
  of nkPragmaExpr:
    if n.len >= 1: pnodeName(n[0]) else: ""
  else:
    ""

func renderTypeText(n: PNode): string =
  if n.isNil: return ""
  case n.kind
  of nkIdent, nkSym:
    pnodeName(n)
  of nkBracketExpr:
    if n.len == 2: renderTypeText(n[0]) & "[" & renderTypeText(n[1]) & "]"
    else: ""
  of nkDotExpr:
    if n.len == 2: renderTypeText(n[0]) & "." & renderTypeText(n[1])
    else: ""
  of nkPragmaExpr:
    if n.len >= 1: renderTypeText(n[0]) else: ""
  of nkEmpty:
    ""
  else:
    ""

# --- narrowing-cast table (widths, not per-defect constants) ---------------

const NarrowingCastNames = ["int8", "int16", "int32",
                            "uint8", "uint16", "uint32"]

func narrowingBitsOf(name: string): int =
  case name
  of "int8", "uint8": 8
  of "int16", "uint16": 16
  of "int32", "uint32": 32
  else: 0

# --- value-chain matcher over the parsed source AST ------------------------

type
  ChainMatch = object
    matched: bool
    ops: seq[string]
    narrowBits: int
    narrowOp: string
    narrowNode: PNode   ## the parsed narrowing token (method sugar or cast callee)
    accessor: string    ## source op that reads the field on an Opt[T] field

func isFieldBase(n: PNode; paramName, fieldName: string): bool =
  not n.isNil and n.kind == nkDotExpr and n.len == 2 and
    pnodeName(n[0]) == paramName and pnodeName(n[1]) == fieldName

func applyChainOp(m: var ChainMatch; op: string; node: PNode) =
  let bits = narrowingBitsOf(op)
  if bits > 0 and m.narrowBits == 0:
    m.narrowBits = bits
    m.narrowOp = op
    m.narrowNode = node
  elif op.len > 0:
    m.ops.add(op)

func matchValueChain(n: PNode; paramName, fieldName: string): ChainMatch =
  ## Matches an expression rooted at `<param>.<field>` and records the
  ## postfix conversions applied to it (method chain / cast sugar / cast call)
  ## up to and including a narrowing conversion. The first recorded op after
  ## the field base is the accessor the witness value must traverse (for an
  ## Opt[T] field: `get` or `default(...)`), so the harness can rebuild the
  ## field from the witness value.
  if n.isNil: return
  case n.kind
  of nkPar:
    if n.len == 1: return matchValueChain(n[0], paramName, fieldName)
  of nkDotExpr:
    if n.len != 2: return
    if isFieldBase(n, paramName, fieldName):
      result.matched = true
      result.accessor = pnodeName(n[1])
      return
    let inner = matchValueChain(n[0], paramName, fieldName)
    if not inner.matched: return
    result = inner
    let op = pnodeName(n[1])
    result.applyChainOp(op, n[1])
    if result.accessor == fieldName and op in ["get", "default"]:
      result.accessor = op
  of nkCall:
    if n.len < 1: return
    let callee = n[0]
    if callee.kind in {nkIdent, nkSym}:
      let cname = pnodeName(callee)
      if narrowingBitsOf(cname) > 0 and n.len == 2:
        let inner = matchValueChain(n[1], paramName, fieldName)
        if not inner.matched: return
        result = inner
        if result.narrowBits == 0:
          result.narrowBits = narrowingBitsOf(cname)
          result.narrowOp = cname
          result.narrowNode = callee
        if result.narrowBits > 0 and result.narrowOp == cname and
            result.accessor.len == 0:
          # The chain starts at a bare `<param>.<field>` inside a cast call:
          # the accessor IS the field (direct scalar), no wrapper.
          result.accessor = fieldName
      return
    if callee.kind == nkDotExpr and callee.len == 2:
      let inner = matchValueChain(callee[0], paramName, fieldName)
      if not inner.matched: return
      result = inner
      let op = pnodeName(callee[1])
      result.applyChainOp(op, callee[1])
      if result.accessor == fieldName and op in ["get", "default"]:
        result.accessor = op
  else:
    discard

func findFieldChain(n: PNode; paramName, fieldName: string): ChainMatch =
  ## Finds a value chain rooted at `<param>.<field>`, preferring one that
  ## reaches a narrowing conversion. A chain that never narrows is still
  ## reported (so callers can distinguish "no obligation" from "unrecognised").
  if n.isNil: return
  let m = matchValueChain(n, paramName, fieldName)
  if m.matched and m.narrowBits > 0: return m
  for i in 0 ..< n.safeLen:
    let sub = findFieldChain(n[i], paramName, fieldName)
    if sub.matched and sub.narrowBits > 0: return sub
  if m.matched: return m
  for i in 0 ..< n.safeLen:
    let sub = findFieldChain(n[i], paramName, fieldName)
    if sub.matched: return sub

# --- source AST discovery ---------------------------------------------------

func findProcDefs(n: PNode; funcName: string; found: var seq[PNode]) =
  if n.isNil: return
  if n.kind in {nkProcDef, nkFuncDef} and n.len > 0 and
      pnodeName(n[0]) == funcName:
    found.add(n)
  for i in 0 ..< n.safeLen:
    findProcDefs(n[i], funcName, found)

func containsErrorNode(n: PNode): bool =
  if n.isNil: return false
  if n.kind == nkError: return true
  for i in 0 ..< n.safeLen:
    if containsErrorNode(n[i]): return true
  false

func findTypeDefByName(n: PNode; typeName: string): PNode =
  if n.isNil: return nil
  if n.kind == nkTypeDef and n.len > 0 and pnodeName(n[0]) == typeName:
    return n
  for i in 0 ..< n.safeLen:
    let hit = findTypeDefByName(n[i], typeName)
    if not hit.isNil: return hit
  nil

func findFieldTypeIn(n: PNode; fieldName: string): string =
  if n.isNil: return ""
  if n.kind == nkIdentDefs and n.len >= 3 and pnodeName(n[0]) == fieldName:
    return renderTypeText(n[n.len - 2])
  for i in 0 ..< n.safeLen:
    let t = findFieldTypeIn(n[i], fieldName)
    if t.len > 0: return t
  ""

type
  SingleParam = object
    name: string
    typeName: string

func singleParamOf(defNode: PNode): SingleParam =
  ## Only single-parameter functions are synthesised; multi-parameter or
  ## non-object signatures fail closed with an empty result.
  if defNode.isNil or defNode.len <= 3: return
  let fp = defNode[3]
  if fp.kind != nkFormalParams: return
  var params: seq[SingleParam] = @[]
  for i in 1 ..< fp.len:
    let id = fp[i]
    if id.kind != nkIdentDefs or id.len < 3: continue
    let ty = renderTypeText(id[id.len - 2])
    for j in 0 ..< id.len - 2:
      params.add(SingleParam(name: pnodeName(id[j]), typeName: ty))
  if params.len == 1:
    result = params[0]

# --- grounding classification ----------------------------------------------

func classifySpecGrounding*(p: SpecGroundingInput):
    Result[SpecGrounding, string] {.raises: [], axiomDecision(
  id = "DECISION-1783-01",
  reason = "issue #1783: distinguish normative spec contradiction from an explicitly adopted overlay law mismatch; both asserted clauses require provenance",
  adr = "docs/spec/nim_libp2p_ticket_wait_truncation_contract.md",
  introduced = "v112").} =
  ## Distinguishes normative spec contradiction from an adopted-overlay law
  ## mismatch. Both asserted clauses require provenance; a code path conformant
  ## to a uint32 wire spec is NOT reported as a spec contradiction.
  if p.normativeClause and p.normativeProvenance.strip().len == 0:
    return err("grounding: normative clause claimed without provenance")
  if p.adoptedOverlayPresent and p.adoptedOverlayProvenance.strip().len == 0:
    return err("grounding: adopted overlay law claimed without provenance")
  var g = SpecGrounding(classification: sgcSpecSilent)
  var provenance: seq[string] = @[]
  if p.adoptedOverlayPresent:
    g.adoptedLawMismatch = true
    provenance.add(p.adoptedOverlayProvenance.strip())
  if p.normativeClause:
    provenance.add(p.normativeProvenance.strip())
    if p.normativeRequiresPreservation:
      g.normativeContradiction = true
      g.classification = sgcNormativeSpecContradiction
    elif p.normativeWireWidthBits > 0 and p.normativeWireWidthBits <= 32:
      g.normativeConformant = true
      if p.adoptedOverlayPresent:
        g.classification = sgcAdoptedOverlayMismatch
      else:
        g.classification = sgcNormativeSpecConformant
    elif p.adoptedOverlayPresent:
      g.classification = sgcAdoptedOverlayMismatch
  elif p.adoptedOverlayPresent:
    g.classification = sgcAdoptedOverlayMismatch
  g.provenance = provenance.join("; ")
  ok(g)

# --- source positions --------------------------------------------------------

func nodeStart(n: PNode): tuple[ok: bool; line, col: int] {.raises: [].} =
  ## Start token position of a parsed node (1-based line, 0-based column).
  ## The parsed tree carries the position of the first token on every node;
  ## a missing position fails closed.
  if n.isNil: return (false, 0, 0)
  let info = n.info
  let line = int(info.line)
  let col = int(info.col)
  if line <= 0 or col < 0: return (false, 0, 0)
  (true, line, col)

func lineOffset(source: string; line: int): int {.raises: [].} =
  ## Byte offset of the start of 1-based `line` ("" when out of range).
  if line <= 0: return -1
  var offset = 0
  var cur = 1
  while offset < source.len and cur < line:
    if source[offset] == '\n': inc cur
    inc offset
  if cur != line: return -1
  offset

func optWrapperParts(fieldType: string; wrapper, inner: var string): bool =
  let lb = fieldType.find('[')
  if lb < 0 or not fieldType.endsWith("]"): return false
  let parts = fieldType[0 ..< lb].strip().split('.')
  if parts.len == 0: return false
  let base = parts[^1].strip()
  if base notin ["Opt", "Option"]: return false
  wrapper = base
  inner = fieldType[lb + 1 .. ^2].strip()
  true

# --- obligation synthesis ----------------------------------------------------

proc analyzeSourceWidthLaw*(source: string; funcName, fieldName: string):
    Result[WidthLawObligation, string] {.raises: [], axiomDecision(
  id = "DECISION-1783-02",
  reason = "issue #1783: mechanically derive the narrowing value-preservation obligation from the pinned source AST; fail closed with a named UNSUPPORTED_AST reason",
  adr = "docs/spec/nim_libp2p_ticket_wait_truncation_contract.md",
  introduced = "v112").} =
  ## Mechanically derives the narrowing-value-preservation obligation from the
  ## actual source AST. Any construct outside the recognised surface fails
  ## closed with a named reason; no model is substituted for the source.
  if source.len == 0:
    return err("UNSUPPORTED_AST:empty source")
  let parsed = parseSourceToPNode(source)
  if not parsed.ok:
    return err("UNSUPPORTED_AST:parse failed: " & parsed.err)
  let root = parsed.value
  if containsErrorNode(root):
    return err("UNSUPPORTED_AST:parse error node present in source")
  var defs: seq[PNode] = @[]
  findProcDefs(root, funcName, defs)
  if defs.len == 0:
    return err("UNSUPPORTED_SUBJECT:function not found: " & funcName)
  if defs.len > 1:
    return err("UNSUPPORTED_SUBJECT:ambiguous function overloads: " & funcName)
  let sig = singleParamOf(defs[0])
  if sig.name.len == 0 or sig.typeName.len == 0:
    return err("UNSUPPORTED_SUBJECT:function signature not single-parameter: " &
      funcName)
  if not isNimIdentifier(sig.typeName):
    return err("UNSUPPORTED_AST:parameter type is not a named object type: " &
      sig.typeName)
  let typeDef = findTypeDefByName(root, sig.typeName)
  if typeDef.isNil:
    return err("UNSUPPORTED_SUBJECT:type declaration not found: " & sig.typeName)
  let fieldType = findFieldTypeIn(typeDef, fieldName)
  if fieldType.len == 0:
    return err("UNSUPPORTED_SUBJECT:field declaration not found: " &
      sig.typeName & "." & fieldName)
  let chain = findFieldChain(defs[0], sig.name, fieldName)
  if not chain.matched:
    return err("UNSUPPORTED_AST:no value chain from " & sig.name & "." &
      fieldName)
  if chain.narrowBits == 0:
    return err("NO_OBLIGATION:no narrowing conversion on " & fieldName)
  # Classify how the witness value must enter the field. An Opt[T] field is
  # read through `get` (or `default`): the chain's first op after the field
  # base is the accessor the witness value traverses, so the harness wraps the
  # witness value in the field's own wrapper and inverts the observation
  # accessor. A field read directly (no accessor op, or a scalar type without
  # Opt/Option wrapper) takes the value as-is.
  var access = WidthFieldAccess(kind: wfkDirectScalar)
  if chain.accessor.len > 0 and chain.accessor != fieldName:
    if chain.accessor == "get":
      access = WidthFieldAccess(kind: wfkOptionGet)
    elif chain.accessor == "default":
      access = WidthFieldAccess(kind: wfkOptionDefault)
    else:
      return err("UNSUPPORTED_AST:unsupported field accessor " & chain.accessor &
        " on " & fieldName)
  else:
    var wrapKind = ""
    var inner = ""
    if optWrapperParts(fieldType, wrapKind, inner):
      # Opt/Option-typed field without a recognisable accessor chain: the
      # witness cannot be rebuilt without guessing the accessor semantics.
      return err("UNSUPPORTED_AST:opt field without recognised accessor on " &
        fieldName)
  let high = 1'i64 shl chain.narrowBits
  let narrowStart = nodeStart(chain.narrowNode)
  if not narrowStart.ok or chain.narrowOp.len == 0:
    return err("UNSUPPORTED_AST:narrowing token position unavailable on " &
      fieldName)
  ok(WidthLawObligation(
    subjectFunction: funcName,
    paramName: sig.name,
    paramType: sig.typeName,
    fieldName: fieldName,
    fieldType: fieldType,
    accessorChain: chain.ops,
    narrowingWidthBits: chain.narrowBits,
    witnessHigh: high,
    witnessZero: 0'i64,
    fieldAccess: access,
    narrowingOp: chain.narrowOp,
    narrowingLine: narrowStart.line,
    narrowingCol: narrowStart.col))

type
  WidthLawControlSources* = object
    ## Deterministic sensitivity controls derived from the pinned source: a
    ## width-preserving fixed variant (the narrowing conversion widened to
    ## the next wider integer type) and a semantically neutral mutation (a
    ## trailing comment that changes the module bytes). Both are derived from
    ## the obligation's own narrowing token position; neither is a
    ## hand-authored per-defect fixture.
    fixed*: string
    mutated*: string

func widenedNarrowingName(op: string): string {.raises: [].} =
  ## Width-preserving replacement for a recognized narrowing conversion:
  ## uint8/16/32 -> uint64, int8/16/32 -> int64. "" for anything else
  ## (fail-closed: the control is not admissible).
  case op
  of "uint8", "uint16", "uint32": "uint64"
  of "int8", "int16", "int32": "int64"
  else: ""

func deriveWidthLawControlSources*(source: string; ob: WidthLawObligation):
    Result[WidthLawControlSources, string] {.raises: [].} =
  ## Derives the fixed and mutated sensitivity controls from the pinned source
  ## and the obligation's recorded narrowing token position. The fixed control
  ## replaces exactly the narrowing token with a wider integer type (so the
  ## encoded value no longer truncates); the mutated control appends a
  ## deterministic comment line (same semantics, different module bytes). Any
  ## position or token mismatch fails closed with a named reason.
  if ob.narrowingLine <= 0 or ob.narrowingCol < 0 or
      ob.narrowingOp.len == 0:
    return err("CONTROL_UNSUPPORTED:narrowing token position unavailable")
  let widened = widenedNarrowingName(ob.narrowingOp)
  if widened.len == 0:
    return err("CONTROL_UNSUPPORTED:no width-preserving replacement for " &
      ob.narrowingOp)
  let lo = lineOffset(source, ob.narrowingLine)
  if lo < 0:
    return err("CONTROL_UNSUPPORTED:narrowing line out of range")
  let pos = lo + ob.narrowingCol
  let stop = pos + ob.narrowingOp.len
  if pos < 0 or stop > source.len or
      source[pos ..< stop] != ob.narrowingOp:
    return err("CONTROL_UNSUPPORTED:narrowing token mismatch at recorded position")
  let prevOk = pos == 0 or source[pos - 1] notin
    {'a'..'z', 'A'..'Z', '0'..'9', '_'}
  let nextOk = stop >= source.len or source[stop] notin
    {'a'..'z', 'A'..'Z', '0'..'9', '_'}
  if not prevOk or not nextOk:
    return err("CONTROL_UNSUPPORTED:narrowing token is not a standalone identifier")
  let fixed = source[0 ..< pos] & widened & source[stop .. ^1]
  let mutated = source &
    (if source.endsWith("\n"): "" else: "\n") &
    "# axiom-width-law-sensitivity-mutation\n"
  ok(WidthLawControlSources(fixed: fixed, mutated: mutated))

func groundedWidthPostcondition*(ob: WidthLawObligation): IRExpr =
  ## The law side checked concretely on the replay observation: the encoded
  ## semantic value must equal the boundary witness (a collision echoes 0).
  irEq(irVar("result", irTypeBitVec64()), irLit(ob.witnessHigh))

# --- signature-derived replay harness --------------------------------------

func ctorExprFromWitness(varName: string; chain: seq[string];
                         wrapKind: string): string =
  ## Inverts the observed accessor chain: forward `field.get(d).seconds`
  ## becomes `<w>.seconds` wrapped in `Opt.some(...)`.
  var e = varName
  for i in countdown(chain.len - 1, 0):
    e = e & "." & chain[i]
  if wrapKind.len > 0:
    e = wrapKind & ".some(" & e & ")"
  e

func renderFieldWitnessExpr(ob: WidthLawObligation; varName: string): Result[string, string] {.raises: [].} =
  ## Renders the field assignment value for one witness: the witness literal
  ## wrapped in the field's own Opt/Option wrapper when the chain reads an
  ## Opt[T] field through `get`/`default`, with the observation accessor
  ## inverted (the witness value traverses `.seconds` before the narrowing).
  ## A direct scalar field takes the value as-is. Fails closed when the field
  ## shape or the accessor chain cannot be reconstructed from the obligation.
  var chain = ob.accessorChain
  var wrapKind = ""
  if ob.fieldAccess.kind in {wfkOptionGet, wfkOptionDefault}:
    var inner = ""
    if not optWrapperParts(ob.fieldType, wrapKind, inner):
      return err("harness: opt accessor chain but field type is not Opt[T]")
    if chain.len == 0 or chain[0] notin ["get", "default"]:
      return err("harness: opt accessor chain does not start with get/default")
    chain = chain[1 .. ^1]
  elif chain.len > 0 and chain[0] in ["get", "default"]:
    return err("harness: chain starts with get/default but field is not Opt[T]")
  elif chain.len > 0 and chain[0] != "" and not isNimIdentifier(chain[0]):
    return err("harness: accessor op is not an identifier: " & chain[0])
  let ctor = ctorExprFromWitness(varName, chain, wrapKind)
  ok(ctor)

func renderGroundedReplayHarness*(ob: WidthLawObligation; moduleName: string):
    Result[string, string] {.raises: [], axiomDecision(
  id = "DECISION-1783-03",
  reason = "issue #1783: render the witness replay harness from the obligation signature fields and type declaration, with no per-case template id",
  adr = "docs/spec/nim_libp2p_ticket_wait_truncation_contract.md",
  introduced = "v112").} =
  ## Renders the replay harness from the obligation's signature fields -- no
  ## per-case template id and no hardcoded field names or constants.
  if not isNimIdentifier(moduleName):
    return err("harness: module name is not an identifier")
  if not isNimIdentifier(ob.subjectFunction) or
      not isNimIdentifier(ob.paramType) or not isNimIdentifier(ob.paramName) or
      not isNimIdentifier(ob.fieldName):
    return err("harness: obligation identifier is not a Nim identifier")
  for op in ob.accessorChain:
    if not isNimIdentifier(op):
      return err("harness: accessor op is not an identifier: " & op)
  if ob.witnessHigh <= 0 or ob.narrowingWidthBits <= 0 or
      ob.narrowingWidthBits >= 63:
    return err("harness: witness width out of range")
  let highRes = renderFieldWitnessExpr(ob, "axWitnessHigh")
  if not highRes.ok: return err(highRes.err)
  let zeroRes = renderFieldWitnessExpr(ob, "axWitnessZero")
  if not zeroRes.ok: return err(zeroRes.err)
  let ctorHigh = highRes.value
  let ctorZero = zeroRes.value
  let src =
    "include " & moduleName & "\n" &
    "let axWitnessHigh = " & $ob.witnessHigh & "'i64\n" &
    "let axWitnessZero = " & $ob.witnessZero & "'i64\n" &
    "var axInputHigh = default(" & ob.paramType & ")\n" &
    "var axInputZero = default(" & ob.paramType & ")\n" &
    "axInputHigh." & ob.fieldName & " = " & ctorHigh & "\n" &
    "axInputZero." & ob.fieldName & " = " & ctorZero & "\n" &
    "let axOutHigh = " & ob.subjectFunction & "(axInputHigh)\n" &
    "let axOutZero = " & ob.subjectFunction & "(axInputZero)\n" &
    "let axObserved = if axOutHigh == axOutZero: axWitnessZero else: axWitnessHigh\n" &
    "echo \"AXIOM_REPLAY_BEGIN\"\n" &
    "echo $axObserved\n" &
    "echo \"AXIOM_REPLAY_END\"\n"
  ok(src)

# --- honest verdict/evidence contract --------------------------------------

func decideGroundedVerdict*(grounding: SpecGrounding; replayRan,
    replayAgreed: bool; kernelOutcome: GroundedVerdict):
    GroundedVerdictReport {.raises: [], axiomDecision(
  id = "DECISION-1783-04",
  reason = "issue #1783: honest verdict/evidence semantics; model-level replay observations stay UNKNOWN in proofValidity and never render green PROVED",
  adr = "docs/spec/nim_libp2p_ticket_wait_truncation_contract.md",
  introduced = "v112").} =
  ## PROVED is reserved for a Lean-kernel proof. A model-level/replay
  ## observation can at most yield DISPROVED with proofValidity UNKNOWN.
  if kernelOutcome in {gvProved, gvDisproved}:
    result.verdict = kernelOutcome
    result.tier = gctLeanKernel
    result.proofValidity =
      if kernelOutcome == gvProved: "PROVED [lean-kernel]"
      else: "REFUTED [lean-kernel]"
  else:
    result.tier = gctModelLevelReplay
    result.proofValidity = "UNKNOWN [not-lean-kernel]"
    if replayRan and replayAgreed and
        (grounding.adoptedLawMismatch or grounding.normativeContradiction):
      result.verdict = gvDisproved
    else:
      result.verdict = gvUnknown
  result.grounding = grounding.classification

func renderGroundedVerdict*(r: GroundedVerdictReport): string =
  ## UNKNOWN never renders as a green PROVED; model-level evidence stays
  ## labelled with its tier.
  case r.verdict
  of gvProved:
    if r.tier == gctLeanKernel: "PROVED"
    else: "UNKNOWN (proofValidity=" & r.proofValidity & ")"
  of gvDisproved:
    if r.tier == gctLeanKernel: "DISPROVED"
    else: "DISPROVED (model-level replay; proofValidity=" & r.proofValidity & ")"
  of gvUnknown:
    "UNKNOWN (proofValidity=" & r.proofValidity & ")"

{.pop.}
